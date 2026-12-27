import AppKit
import SpinnetCore

struct PinnedWindowTarget {
    let windowID: CGWindowID
    let processIdentifier: pid_t
    let element: AXUIElement
    let frame: CGRect
}

protocol PinnedWindowPicture: AnyObject {
    /// Called on any thread when the capture ends without `stop()`.
    var onStop: (() -> Void)? { get set }
    /// `frame` is in global points from the top-left of the primary display.
    func show(at frame: CGRect, onClick: @escaping () -> Void)
    func hide()
    func stop()
}

/// macOS lets no App change the level of another App's window, so a pinned
/// window is a live picture in a floating panel of Spinnet's own, shown over
/// the window whenever another window could cover it. The pins are read and
/// changed only on the main thread.
final class PinnedWindows {
    struct Native {
        var windows: () -> [OnScreenWindow] = OnScreenWindow.current
        var exists: (CGWindowID) -> Bool = OnScreenWindow.exists
        var frontmost: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        /// Asks the window's App, which may be slow to answer. Never on main.
        var anotherWindowHasFocus: (PinnedWindowTarget) -> Bool
        var bringToFront: (PinnedWindowTarget) -> Void
        /// Blocks until the capture has started. Never on main.
        var makePicture: (PinnedWindowTarget) throws -> PinnedWindowPicture = { try CapturedWindowPicture(of: $0) }
    }

    private final class Pin {
        let target: PinnedWindowTarget
        let owner: PluginID
        let picture: PinnedWindowPicture
        var anotherWindowHasFocus = false
        var isAskingForFocus = false

        init(target: PinnedWindowTarget, owner: PluginID, picture: PinnedWindowPicture) {
            self.target = target
            self.owner = owner
            self.picture = picture
        }
    }

    static let limit = 8
    private static let refreshInterval: TimeInterval = 0.1

    private let native: Native
    private let report: (String) -> Void
    private let appMessaging = DispatchQueue(label: "com.vulpsecula.Spinnet.pinned-windows", qos: .userInteractive)
    private var pins: [Pin] = []
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init(native: Native, report: @escaping (String) -> Void) {
        self.native = native
        self.report = report
    }

    func toggle(_ target: PinnedWindowTarget, owner: PluginID) throws {
        let wasPinned = onMain { () -> Bool in
            guard let pin = pinned(target.windowID) else { return false }
            remove(pin)
            report(localized("Window unpinned"))
            return true
        }
        guard !wasPinned else { return }
        guard target.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            throw PluginHostServiceError.unavailable("The focused window belongs to Spinnet")
        }
        guard onMain({ pins.count < Self.limit }) else {
            throw PluginHostServiceError.unavailable("Too many windows are pinned")
        }
        let picture = try native.makePicture(target)
        onMain { add(Pin(target: target, owner: owner, picture: picture)) }
    }

    func unpinAll(of owner: PluginID) {
        onMain { pins.filter { $0.owner == owner }.forEach(remove) }
    }

    func unpinAll() {
        onMain { pins.forEach(remove) }
    }

    func refresh() {
        guard !pins.isEmpty else { return }
        let windows = native.windows()
        let frontmost = native.frontmost()
        for pin in pins {
            switch PinnedWindowVisibility(of: pin.target, among: windows, frontmost: frontmost) {
            case .offScreen:
                if native.exists(pin.target.windowID) { pin.picture.hide() } else { remove(pin) }
            case .clear:
                pin.anotherWindowHasFocus = false
                pin.picture.hide()
            case .behindItsOwnApp(let frame):
                askForFocus(pin)
                if pin.anotherWindowHasFocus { show(pin, at: frame) } else { pin.picture.hide() }
            case .coverable(let frame):
                pin.anotherWindowHasFocus = false
                show(pin, at: frame)
            }
        }
    }

    private func show(_ pin: Pin, at frame: CGRect) {
        pin.picture.show(at: frame) { [appMessaging, native] in
            appMessaging.async { native.bringToFront(pin.target) }
        }
    }

    private func askForFocus(_ pin: Pin) {
        guard !pin.isAskingForFocus else { return }
        pin.isAskingForFocus = true
        appMessaging.async { [native, weak self] in
            let answer = native.anotherWindowHasFocus(pin.target)
            DispatchQueue.main.async {
                pin.isAskingForFocus = false
                guard pin.anotherWindowHasFocus != answer else { return }
                pin.anotherWindowHasFocus = answer
                self?.refresh()
            }
        }
    }

    private func add(_ pin: Pin) {
        guard pinned(pin.target.windowID) == nil else { return pin.picture.stop() }
        pins.append(pin)
        pin.picture.onStop = { [weak self, weak pin] in
            DispatchQueue.main.async {
                guard let self, let pin, self.pins.contains(where: { $0 === pin }) else { return }
                self.remove(pin)
                if self.native.exists(pin.target.windowID) { self.report(localized("Window unpinned")) }
            }
        }
        report(localized("Window pinned"))
        startWatching()
        refresh()
    }

    private func remove(_ pin: Pin) {
        pins.removeAll { $0 === pin }
        pin.picture.stop()
        if pins.isEmpty { stopWatching() }
    }

    private func pinned(_ windowID: CGWindowID) -> Pin? {
        pins.first { $0.target.windowID == windowID }
    }

    /// Notifications cover the picture's most visible changes at once; the
    /// timer covers windows that move, close or come forward within one App.
    private func startWatching() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        observers = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification].map {
            NSWorkspace.shared.notificationCenter.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            }
        }
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
    }

    private func onMain<T>(_ work: () -> T) -> T {
        Thread.isMainThread ? work() : DispatchQueue.main.sync(execute: work)
    }
}

struct OnScreenWindow: Equatable {
    let id: CGWindowID
    let processIdentifier: pid_t
    let layer: Int
    let frame: CGRect

    /// Front to back, without fully transparent windows.
    static func current() -> [OnScreenWindow] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (windows as? [[String: Any]] ?? []).compactMap { window in
            guard let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let processIdentifier = window[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = window[kCGWindowLayer as String] as? Int,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return OnScreenWindow(id: id, processIdentifier: processIdentifier, layer: layer, frame: frame)
        }
    }

    static func exists(_ id: CGWindowID) -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]] ?? []
        return windows.contains { $0[kCGWindowNumber as String] as? CGWindowID == id }
    }

    /// Accessibility names no window ID. The focused window is the frontmost
    /// of its App's windows with its frame, so the first match is the window.
    static func frontmost(of processIdentifier: pid_t, at frame: CGRect, among windows: [OnScreenWindow]) -> OnScreenWindow? {
        windows.first {
            $0.processIdentifier == processIdentifier
                && abs($0.frame.minX - frame.minX) <= 2 && abs($0.frame.minY - frame.minY) <= 2
                && abs($0.frame.width - frame.width) <= 2 && abs($0.frame.height - frame.height) <= 2
        }
    }
}

enum PinnedWindowVisibility: Equatable {
    case offScreen
    case clear
    /// Its App is in front, with something of the App's own over the window.
    /// That may be a sheet or a pop-up of the window, which must stay usable.
    case behindItsOwnApp(CGRect)
    case coverable(CGRect)

    init(of target: PinnedWindowTarget, among windows: [OnScreenWindow], frontmost: pid_t?) {
        guard let index = windows.firstIndex(where: { $0.id == target.windowID }) else { self = .offScreen; return }
        let window = windows[index]
        func overlaps(_ other: OnScreenWindow) -> Bool {
            other.id != window.id && other.layer == window.layer && other.frame.intersects(window.frame)
        }
        if frontmost == window.processIdentifier {
            self = windows[..<index].contains(where: overlaps) ? .behindItsOwnApp(window.frame) : .clear
        } else {
            self = windows.contains(where: overlaps) ? .coverable(window.frame) : .clear
        }
    }
}
