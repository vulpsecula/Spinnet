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
    /// Ready over the window but invisible, so that `show` takes no time.
    func standBy(at frame: CGRect)
    func hide()
    func stop()
}

/// macOS lets no App change the level of another App's window, so a pinned
/// window is a live picture in a floating panel of Spinnet's own. macOS tells
/// of a covering window only after drawing it, so the picture is up before one
/// can come: all the time another window is in use, letting the mouse through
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
        /// with `true` when the App has just made an ordinary window, for as
        /// long as the answer is kept. Never on main.
        var watchFocus: (PinnedWindowTarget, @escaping (Bool) -> Void) -> AnyObject? = { AppFocusObserver(of: $0, onChange: $1) }
        /// Calls back on main before a left click reaches the window under it,
        /// for as long as the answer is kept.
        var watchClicks: (@escaping (CGPoint) -> Void) -> AnyObject? = { LeftClickTap(handler: $0) }
        var waitForNextFrame: () -> Void = {
            Thread.sleep(forTimeInterval: 1.5 / Double(max(60, NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60)))
        }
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
        var needsNewerFocus = false
        var expectsCoverUntil: TimeInterval = 0
        var isShown = false
        var focusObserver: AnyObject?

        init(target: PinnedWindowTarget, owner: PluginID, picture: PinnedWindowPicture) {
            self.target = target
            self.owner = owner
            self.picture = picture
        }
    }

    static let limit = 8
    private static let refreshInterval: TimeInterval = 0.1
    private static let expectedCoverLifetime: TimeInterval = 0.5

    private let native: Native
    private let report: (String) -> Void
    private let appMessaging = DispatchQueue(label: "com.vulpsecula.Spinnet.pinned-windows", qos: .userInteractive)
    private var pins: [Pin] = []
    private var raised: [CGWindowID] = []
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var clickWatch: AnyObject?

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
            pin.isShown = false
            let expectsCover = native.now() < pin.expectsCoverUntil
            let visibility = PinnedWindowVisibility(of: pin.target, among: windows, frontmost: frontmost)
            switch visibility {
            case .inFront, .behindItsOwnApp: askForFocus(pin)
            case .offScreen, .uncovered, .covered: pin.anotherWindowHasFocus = false
            }
            switch visibility {
            case .offScreen:
                if native.exists(pin.target.windowID) { pin.picture.hide() } else { remove(pin) }
            case .inFront(let frame), .behindItsOwnApp(let frame):
                if expectsCover || pin.anotherWindowHasFocus {
                    show(pin, at: frame, takesClicks: pin.anotherWindowHasFocus && visibility != .inFront(frame))
                    shown.append((pin, frame))
                } else {
                    pin.picture.standBy(at: frame)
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
    /// after drawing it, so the picture goes up before the click arrives.
    private func mouseDown(at point: CGPoint) {
        let pictures = Set(pins.map(\.picture.windowID))
        let windows = native.windows().filter { !pictures.contains($0.id) }
        guard let clicked = windows.firstIndex(where: { $0.frame.contains(point) }) else { return }
        var isNewlyExpected = false
        for pin in pins {
            guard let index = windows.firstIndex(where: { $0.id == pin.target.windowID }), index < clicked,
                  windows[clicked].layer == windows[index].layer,
                  windows[clicked].frame.intersects(windows[index].frame) else { continue }
            isNewlyExpected = isNewlyExpected || !pin.isShown
            pin.expectsCoverUntil = native.now() + Self.expectedCoverLifetime
        }
        refresh()
        // The click must not overtake the picture on its way to the screen.
        if isNewlyExpected { native.waitForNextFrame() }
    }

    private func show(_ pin: Pin, at frame: CGRect, takesClicks: Bool) {
        pin.isShown = true
        pin.picture.show(at: frame, takesClicks: takesClicks) { [appMessaging, native] in
            appMessaging.async { native.bringToFront(pin.target) }
        }
    }

    private func askForFocus(_ pin: Pin) {
        guard !pin.isAskingForFocus else { pin.needsNewerFocus = true; return }
        pin.isAskingForFocus = true
        pin.needsNewerFocus = false
        appMessaging.async { [native, weak self] in
            let answer = native.anotherWindowHasFocus(pin.target)
            DispatchQueue.main.async {
                pin.isAskingForFocus = false
                guard pin.anotherWindowHasFocus != answer || pin.needsNewerFocus else { return }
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
            let observer = native.watchFocus(target) { [weak self, weak pin] madeWindow in
                guard let self else { return }
                if madeWindow, let pin { pin.expectsCoverUntil = self.native.now() + Self.expectedCoverLifetime }
                self.refresh()
            }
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
        clickWatch = native.watchClicks { [weak self] in self?.mouseDown(at: $0) }
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        clickWatch = nil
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

    /// Counts a minimised or hidden window too, which
    /// `CGWindowListCopyWindowInfo` leaves out when asked for one window.
    static func exists(_ id: CGWindowID) -> Bool {
        var ids = [UnsafeRawPointer(bitPattern: UInt(id))]
        guard let list = CFArrayCreate(nil, &ids, 1, nil),
              let windows = CGWindowListCreateDescriptionFromArray(list) as? [Any] else { return false }
        return !windows.isEmpty
    }

    /// While a window is captured, macOS lays its indicator over the window's
    /// title bar buttons as one more window of the same App.
    func isSharingIndicator(on window: OnScreenWindow) -> Bool {
        processIdentifier == window.processIdentifier && window.frame.contains(frame)
            && frame.width <= 100 && frame.height <= 32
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
        let covering = windows[..<index].filter {
            $0.layer == window.layer && $0.frame.intersects(window.frame) && !$0.isSharingIndicator(on: window)
        }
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
    private let onChange: (Bool) -> Void

    init?(of target: PinnedWindowTarget, onChange: @escaping (Bool) -> Void) {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, element, notification, context in
            guard let context else { return }
            Unmanaged<AppFocusObserver>.fromOpaque(context).takeUnretainedValue()
                .receive(notification as String, from: element)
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

    private func receive(_ notification: String, from element: AXUIElement) {
        onChange(false)
        guard notification == kAXWindowCreatedNotification else { return }
        // The App may be slow to answer, so never on main.
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            AXUIElementSetMessagingTimeout(element, 0.25)
            var subrole: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole) == .success,
                  subrole as? String == kAXStandardWindowSubrole else { return }
            DispatchQueue.main.async { self?.onChange(true) }
        }
    }

    /// The callback holds no reference, so it must not run during or after
    /// this: the last reference goes on the main thread, where it runs.
    deinit {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}
