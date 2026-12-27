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
    var windowID: CGWindowID { get }
    /// `frame` is in global points from the top-left of the primary display.
    /// Without `takesClicks` the mouse reaches the window under the picture.
    /// `raise()` or `place(below:)` puts the picture on screen.
    func show(at frame: CGRect, takesClicks: Bool, onClick: @escaping () -> Void)
    /// Above every ordinary window, and above pictures raised earlier.
    func raise()
    /// Among ordinary windows, directly behind another App's window.
    func place(below windowID: CGWindowID)
    func hide()
    func stop()
}

/// macOS lets no App change the level of another App's window, so a pinned
/// window is a live picture in a floating panel of Spinnet's own. macOS tells
/// of a covering window only after drawing it, so the picture is up before one
/// can come: all the time another App is in front, letting the mouse through
/// while the window itself is uncovered. The pins are read and changed only on
/// the main thread.
final class PinnedWindows {
    struct Native {
        var windows: () -> [OnScreenWindow] = OnScreenWindow.current
        var exists: (CGWindowID) -> Bool = OnScreenWindow.exists
        var frontmost: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        /// Asks the window's App, which may be slow to answer. Never on main.
        var anotherWindowHasFocus: (PinnedWindowTarget) -> Bool
        var bringToFront: (PinnedWindowTarget) -> Void
        /// Calls back on main when the App's focused window may have changed,
        /// for as long as the answer is kept. Never on main.
        var watchFocus: (PinnedWindowTarget, @escaping () -> Void) -> AnyObject? = { AppFocusObserver(of: $0, onChange: $1) }
        var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        /// Blocks until the capture has started. Never on main.
        var makePicture: (PinnedWindowTarget) throws -> PinnedWindowPicture = { try CapturedWindowPicture(of: $0) }
    }

    private final class Pin {
        let target: PinnedWindowTarget
        let owner: PluginID
        let picture: PinnedWindowPicture
        var anotherWindowHasFocus = false
        var isAskingForFocus = false
        var expectsCoverUntil: TimeInterval = 0
        var focusObserver: AnyObject?

        init(target: PinnedWindowTarget, owner: PluginID, picture: PinnedWindowPicture) {
            self.target = target
            self.owner = owner
            self.picture = picture
        }
    }

    static let limit = 8
    private static let refreshInterval: TimeInterval = 0.1
    private static let expectedCoverLifetime: TimeInterval = 0.3

    private let native: Native
    private let report: (String) -> Void
    private let appMessaging = DispatchQueue(label: "com.vulpsecula.Spinnet.pinned-windows", qos: .userInteractive)
    private var pins: [Pin] = []
    private var raised: [CGWindowID] = []
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var clickMonitor: Any?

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
        let pictures = Set(pins.map(\.picture.windowID))
        let onScreen = native.windows()
        let windows = onScreen.filter { !pictures.contains($0.id) }
        let frontmost = native.frontmost()
        var shown: [(pin: Pin, frame: CGRect)] = []
        var inFront: [OnScreenWindow] = []
        for pin in pins {
            let expectsCover = native.now() < pin.expectsCoverUntil
            let visibility = PinnedWindowVisibility(of: pin.target, among: windows, frontmost: frontmost)
            if case .behindItsOwnApp = visibility { askForFocus(pin) } else { pin.anotherWindowHasFocus = false }
            switch visibility {
            case .offScreen:
                if native.exists(pin.target.windowID) { pin.picture.hide() } else { remove(pin) }
            case .inFront(let frame), .behindItsOwnApp(let frame):
                if expectsCover || pin.anotherWindowHasFocus {
                    show(pin, at: frame, takesClicks: pin.anotherWindowHasFocus)
                    shown.append((pin, frame))
                } else {
                    pin.picture.hide()
                    inFront += windows.filter { $0.id == pin.target.windowID }
                }
            case .uncovered(let frame):
                show(pin, at: frame, takesClicks: false)
                shown.append((pin, frame))
            case .covered(let frame):
                show(pin, at: frame, takesClicks: true)
                shown.append((pin, frame))
            }
        }
        arrange(shown, behind: inFront, among: windows, onScreen: onScreen)
    }

    /// Pictures keep the order of their windows. A pinned window in use is no
    /// picture, so the pictures it overlaps go behind it instead of above.
    private func arrange(_ shown: [(pin: Pin, frame: CGRect)], behind inFront: [OnScreenWindow],
                         among windows: [OnScreenWindow], onScreen: [OnScreenWindow]) {
        let ranks = Dictionary(windows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: min)
        var floating: [Pin] = []
        for (pin, frame) in shown.sorted(by: { ranks[$0.pin.target.windowID, default: 0] < ranks[$1.pin.target.windowID, default: 0] }) {
            let rank = ranks[pin.target.windowID, default: 0]
            let lowest = inFront.filter { $0.frame.intersects(frame) && ranks[$0.id, default: 0] < rank }
                .max { ranks[$0.id, default: 0] < ranks[$1.id, default: 0] }
            guard let lowest else { floating.append(pin); continue }
            if !Self.isPlaced(pin.picture.windowID, below: lowest, among: onScreen, ignoring: pins.map(\.picture.windowID)) {
                pin.picture.place(below: lowest.id)
            }
        }
        let order = floating.map(\.target.windowID)
        guard order != raised else { return }
        raised = order
        floating.reversed().forEach { $0.picture.raise() }
    }

    private static func isPlaced(_ picture: CGWindowID, below window: OnScreenWindow, among windows: [OnScreenWindow],
                                 ignoring pictures: [CGWindowID]) -> Bool {
        guard let upper = windows.firstIndex(where: { $0.id == window.id }),
              let lower = windows.firstIndex(where: { $0.id == picture }), upper < lower else { return false }
        return windows[(upper + 1)..<lower].allSatisfy { pictures.contains($0.id) }
    }

    /// A click raises the window it lands on, and macOS tells of that only
    /// after drawing it, so the picture goes up on the click itself.
    func mouseDown(at point: CGPoint) {
        let pictures = Set(pins.map(\.picture.windowID))
        let windows = native.windows().filter { !pictures.contains($0.id) }
        guard let clicked = windows.firstIndex(where: { $0.frame.contains(point) }) else { return }
        for pin in pins {
            guard let index = windows.firstIndex(where: { $0.id == pin.target.windowID }), index < clicked,
                  windows[clicked].layer == windows[index].layer,
                  windows[clicked].frame.intersects(windows[index].frame) else { continue }
            pin.expectsCoverUntil = native.now() + Self.expectedCoverLifetime
        }
        refresh()
    }

    private func show(_ pin: Pin, at frame: CGRect, takesClicks: Bool) {
        pin.picture.show(at: frame, takesClicks: takesClicks) { [appMessaging, native] in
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
        appMessaging.async { [native, weak self, weak pin] in
            guard let target = pin?.target else { return }
            let observer = native.watchFocus(target) { [weak self] in self?.refresh() }
            DispatchQueue.main.async { pin?.focusObserver = observer }
        }
    }

    private func remove(_ pin: Pin) {
        pins.removeAll { $0 === pin }
        raised.removeAll { $0 == pin.target.windowID }
        pin.picture.stop()
        if pins.isEmpty { stopWatching() }
    }

    private func pinned(_ windowID: CGWindowID) -> Pin? {
        pins.first { $0.target.windowID == windowID }
    }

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
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let point = event.cgEvent?.location else { return }
            self?.mouseDown(at: point)
        }
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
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
    case inFront(CGRect)
    /// Its App is in front, with something of the App's own over the window.
    /// That may be a sheet or a pop-up of the window, which must stay usable.
    case behindItsOwnApp(CGRect)
    case uncovered(CGRect)
    case covered(CGRect)

    init(of target: PinnedWindowTarget, among windows: [OnScreenWindow], frontmost: pid_t?) {
        guard let index = windows.firstIndex(where: { $0.id == target.windowID }) else { self = .offScreen; return }
        let window = windows[index]
        let covering = windows[..<index].filter { $0.layer == window.layer && $0.frame.intersects(window.frame) }
        if covering.contains(where: { $0.processIdentifier != window.processIdentifier }) {
            self = .covered(window.frame)
        } else if frontmost == window.processIdentifier {
            self = covering.isEmpty ? .inFront(window.frame) : .behindItsOwnApp(window.frame)
        } else {
            self = covering.isEmpty ? .uncovered(window.frame) : .covered(window.frame)
        }
    }
}

final class AppFocusObserver {
    private let observer: AXObserver
    private let onChange: () -> Void

    init?(of target: PinnedWindowTarget, onChange: @escaping () -> Void) {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            Unmanaged<AppFocusObserver>.fromOpaque(context).takeUnretainedValue().onChange()
        }
        guard AXObserverCreate(target.processIdentifier, callback, &created) == .success, let created else { return nil }
        observer = created
        self.onChange = onChange
        let application = AXUIElementCreateApplication(target.processIdentifier)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for notification in [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification, kAXApplicationDeactivatedNotification] {
            AXObserverAddNotification(created, application, notification as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
    }

    /// The callback holds no reference, so it must not run during or after
    /// this: the last reference goes on the main thread, where it runs.
    deinit {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}
