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
    /// What is under the picture shows through `openings`.
    /// `raise()` or `place(below:)` puts the picture on screen.
    func show(at frame: CGRect, openings: [CGRect], takesClicks: Bool, onClick: @escaping () -> Void)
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
        /// Asks the window's App, which may be slow to answer: `nil` when it
        /// does not. Never on main.
        var anotherWindowHasFocus: (PinnedWindowTarget) -> Bool?
        var bringToFront: (PinnedWindowTarget) -> Void
        /// The window's frame as its App has it. Never on main.
        var frame: (PinnedWindowTarget) -> CGRect?
        /// Calls back on main when the App's focused window may have changed,
        /// with `true` when the App has just made an ordinary window, for as
        /// long as the answer is kept. Never on main.
        var watchFocus: (PinnedWindowTarget, @escaping (Bool) -> Void) -> AnyObject? = { AppFocusObserver(of: $0, onChange: $1) }
        /// Whether what covers the window at a frame is no window of the App's
        /// but a sheet or a pop-up. Never on main.
        var isPopUp: (PinnedWindowTarget, CGRect) -> Bool
        /// Calls back on main before input reaches any App, for as long as the
        /// answer is kept.
        var watchInput: (@escaping (PinnedWindowInput) -> Void) -> AnyObject? = { InputTap(handler: $0) }
        var isCommandDown: () -> Bool = { CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) }
        var isButtonDown: () -> Bool = {
            [.left, .right, .center].contains { CGEventSource.buttonState(.combinedSessionState, button: $0) }
        }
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
        /// Where the window was when the cover was first expected.
        var expectedAt: CGRect?
        /// The size the window list and the window's App last agreed on.
        var fullSize: CGSize
        var isShrunk = false
        var isAskingForFrame = false
        /// The listed size that `isShrunk` was last answered for.
        var answeredSize: CGSize?
        /// Where the window was when a button went down on it, until it comes up.
        var heldAt: CGRect?
        var heldSince: TimeInterval = 0
        var movesUntil: TimeInterval = 0
        var isAskingForPopUp = false
        var isShown = false
        var missingSince: TimeInterval?
        var shownAt: CGRect?
        var openings: [CGRect] = []
        var takesClicks = false
        var focusObserver: AnyObject?

        init(target: PinnedWindowTarget, owner: PluginID, picture: PinnedWindowPicture) {
            self.target = target
            self.owner = owner
            self.picture = picture
            fullSize = target.frame.size
        }
    }

    static let limit = 8
    private static let refreshInterval: TimeInterval = 0.1
    private static let expectedRefreshInterval: TimeInterval = 1.0 / 60
    private static let expectedCoverLifetime: TimeInterval = 0.5
    /// An App can take most of a second to open a window from its menu. Keys
    /// hold for less, since typing may go on in the window itself.
    private static let expectedCoverLifetimeAfterClick: TimeInterval = 1.5
    /// A window that moves, closes or comes up is told of at once in other
    /// ways, except by a few Apps.
    private static let restingRefreshInterval: TimeInterval = 0.5
    private static let timeBeforeResting: TimeInterval = 3
    private static let missingTolerance: TimeInterval = 0.3
    private static let restingTime: TimeInterval = 0.2

    private let native: Native
    private let report: (String) -> Void
    private let appMessaging = DispatchQueue(label: "com.vulpsecula.Spinnet.pinned-windows", qos: .userInteractive)
    private var pins: [Pin] = []
    private var raised: [CGWindowID] = []
    private var timer: Timer?
    private var lastSeen: (windows: [OnScreenWindow], frontmost: pid_t?) = ([], nil)
    private var lastChange: TimeInterval = 0
    private var observers: [NSObjectProtocol] = []
    private var inputWatch: AnyObject?
    private var expectingTimer: Timer?
    private var commandMayStayDown = false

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
        refresh(onScreen: native.windows())
    }

    private func refresh(onScreen: [OnScreenWindow]) {
        let pictures = Set(pins.map(\.picture.windowID))
        let windows = onScreen.filter { !pictures.contains($0.id) }
        let frontmost = native.frontmost()
        let now = native.now()
        if commandMayStayDown {
            // Cmd-Tab switches only when Command comes up.
            commandMayStayDown = native.isCommandDown()
            pins.filter { now < $0.expectsCoverUntil }.forEach { $0.expectsCoverUntil = max($0.expectsCoverUntil, now + Self.expectedCoverLifetime) }
        }
        // macOS may count the button only once the App has it.
        pins.filter { $0.heldAt != nil && now - $0.heldSince > Self.restingTime && !native.isButtonDown() }.forEach { $0.heldAt = nil }
        var shown: [(pin: Pin, frame: CGRect)] = []
        var inFront: [OnScreenWindow] = []
        let states = pins.map { ($0, PinnedWindowVisibility(of: $0.target, among: windows, frontmost: frontmost)) }
        // macOS draws the indicator otherwise on the window in use, so there
        // the pictures over it show the real one.
        let openings = states.filter(\.1.isInFront).compactMap { indicator(on: $0.0.target.windowID, among: windows) }
        for (pin, visibility) in states {
            let wasShown = pin.isShown
            pin.isShown = false
            if let frame = visibility.frame, let expected = pin.expectedAt, expected != frame { pin.expectsCoverUntil = 0 }
            let expectsCover = now < pin.expectsCoverUntil
            if !expectsCover { pin.expectedAt = nil }
            switch visibility {
            case .inFront, .behindItsOwnApp: askForFocus(pin)
            case .offScreen, .uncovered, .covered: pin.anotherWindowHasFocus = false
            }
            if let frame = visibility.frame, isShrunk(pin, listed: frame) {
                pin.picture.standBy(at: frame)
                continue
            }
            switch visibility {
            case .inFront(let frame) where pin.heldAt != nil, .uncovered(let frame) where pin.heldAt != nil:
                // The window may be dragged, and its picture would trail behind.
                pin.picture.standBy(at: frame)
                inFront += windows.filter { $0.id == pin.target.windowID }
            case .offScreen:
                if !native.exists(pin.target.windowID) {
                    remove(pin)
                } else if onScreen.contains(where: { $0.id == pin.picture.windowID }) {
                    pin.picture.hide()
                } // Otherwise both are on another Desktop, and come back together.
            case .inFront(let frame), .behindItsOwnApp(let frame):
                if expectsCover, !visibility.isInFront, !pin.anotherWindowHasFocus { askForPopUp(pin, among: windows) }
                if expectsCover || pin.anotherWindowHasFocus {
                    follow(pin, to: frame, wasShown: wasShown)
                    show(pin, at: frame, openings: openings, takesClicks: pin.anotherWindowHasFocus && !visibility.isInFront)
                    shown.append((pin, frame))
                } else {
                    pin.picture.standBy(at: frame)
                    inFront += windows.filter { $0.id == pin.target.windowID }
                }
            case .uncovered(let frame):
                follow(pin, to: frame, wasShown: wasShown)
                show(pin, at: frame, openings: openings, takesClicks: false)
                shown.append((pin, frame))
            case .covered(let frame):
                follow(pin, to: frame, wasShown: wasShown)
                show(pin, at: frame, openings: openings, takesClicks: true)
                shown.append((pin, frame))
            }
        }
        arrange(shown, behind: inFront, among: windows, onScreen: onScreen)
        if onScreen != lastSeen.windows || frontmost != lastSeen.frontmost {
            lastSeen = (onScreen, frontmost)
            lastChange = now
        }
        // The picture of a window in use is not up yet when something covers it.
        let isInUse = states.contains { $0.1.isInFront || $0.1.isBehindItsOwnApp }
        setRefreshInterval(isInUse || now - lastChange < Self.timeBeforeResting ? Self.refreshInterval : Self.restingRefreshInterval)
    }

    /// The window list can be a moment behind what a notification tells.
    private func stopResting() {
        lastChange = native.now()
        setRefreshInterval(Self.refreshInterval)
    }

    var currentRefreshInterval: TimeInterval? { timer?.timeInterval }

    private func setRefreshInterval(_ interval: TimeInterval) {
        guard !pins.isEmpty, timer?.timeInterval != interval else { return }
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Whether Stage Manager has made the window a thumbnail in its strip, or
    /// is about to. A picture would lie over the App's icon there. Only the
    /// window list tells the thumbnail's size, its App still has the real one.
    private func isShrunk(_ pin: Pin, listed frame: CGRect) -> Bool {
        guard frame.size != pin.fullSize, pin.heldAt == nil else {
            pin.isShrunk = false
            pin.answeredSize = nil
            return false
        }
        if frame.size != pin.answeredSize, !pin.isAskingForFrame {
            pin.isAskingForFrame = true
            appMessaging.async { [native, weak self] in
                let real = native.frame(pin.target)
                DispatchQueue.main.async {
                    pin.isAskingForFrame = false
                    guard let real else { return }
                    pin.answeredSize = frame.size
                    pin.isShrunk = real.width - frame.width > 2 || real.height - frame.height > 2
                    guard !pin.isShrunk else { return }
                    pin.fullSize = frame.size
                    self?.refresh()
                }
            }
        }
        // An App being left can take a while to answer, and the window shrinks
        // meanwhile.
        return pin.isShrunk || (frame.width < pin.fullSize.width && frame.height < pin.fullSize.height)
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
            returnToDesktop(pin, among: onScreen)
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

    /// A picture put up while the Desktops change can end up on the one left.
    private func returnToDesktop(_ pin: Pin, among onScreen: [OnScreenWindow]) {
        guard !onScreen.contains(where: { $0.id == pin.picture.windowID }) else { return pin.missingSince = nil }
        let since = pin.missingSince ?? native.now()
        pin.missingSince = since
        guard native.now() - since > Self.missingTolerance, let frame = pin.shownAt else { return }
        pin.missingSince = nil
        pin.picture.hide()
        raised.removeAll()
        show(pin, at: frame, openings: pin.openings, takesClicks: pin.takesClicks)
    }

    private static func isPlaced(_ picture: CGWindowID, below window: OnScreenWindow, among windows: [OnScreenWindow],
                                 ignoring pictures: [CGWindowID]) -> Bool {
        guard let upper = windows.firstIndex(where: { $0.id == window.id }),
              let lower = windows.firstIndex(where: { $0.id == picture }), upper < lower else { return false }
        return windows[(upper + 1)..<lower].allSatisfy { pictures.contains($0.id) }
    }

    /// Input is what brings most windows up, and macOS tells of a new cover
    /// only after drawing it, so the picture goes up before the input arrives.
    private func receive(_ input: PinnedWindowInput) {
        stopResting()
        let pictures = Set(pins.map(\.picture.windowID))
        let onScreen = native.windows()
        let windows = onScreen.filter { !pictures.contains($0.id) }
        var mustWait = false, mayBeCovered = false, isHeld = false
        for pin in pins {
            guard let index = windows.firstIndex(where: { $0.id == pin.target.windowID }) else { continue }
            let frame = windows[index].frame
            if case .button(let point, let isDown) = input {
                let wasDragged = pin.heldAt.map { $0 != frame } ?? false
                pin.heldAt = nil
                if isDown, windows[index].isClicked(at: point, among: windows) {
                    (pin.heldAt, pin.heldSince) = (frame, native.now())
                    isHeld = true
                }
                // Letting go of the window brings nothing over it.
                if wasDragged, !isDown { continue }
            }
            guard input.mayCover(windowAt: index, among: windows) else { continue }
            mustWait = mustWait || !pin.isShown
            mayBeCovered = true
            pin.expectedAt = frame
            pin.expectsCoverUntil = native.now()
                + (input == .command ? Self.expectedCoverLifetime : Self.expectedCoverLifetimeAfterClick)
        }
        guard mayBeCovered else {
            if isHeld { refresh(onScreen: onScreen) }
            return
        }
        if input == .command { commandMayStayDown = true }
        refresh(onScreen: onScreen)
        startExpecting()
        // The input must not overtake the picture on its way to the screen.
        if mustWait { native.waitForNextFrame() }
    }

    /// A window that something other than the mouse moves takes its picture
    /// along, which is too slow at the usual rate.
    private func follow(_ pin: Pin, to frame: CGRect, wasShown: Bool) {
        guard wasShown, let shownAt = pin.shownAt, shownAt != frame else { return }
        pin.movesUntil = native.now() + Self.restingTime
        startExpecting()
    }

    /// Follows the windows closely while one is about to change, or moves.
    private func startExpecting() {
        guard expectingTimer == nil else { return }
        let timer = Timer(timeInterval: Self.expectedRefreshInterval, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            self.refresh()
            let now = self.native.now()
            if !self.pins.contains(where: { now < max($0.expectsCoverUntil, $0.movesUntil) }) {
                timer.invalidate()
                self.expectingTimer = nil
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        expectingTimer = timer
    }

    /// A sheet or a pop-up of the window must not stay under the picture.
    private func askForPopUp(_ pin: Pin, among windows: [OnScreenWindow]) {
        guard !pin.isAskingForPopUp, let index = windows.firstIndex(where: { $0.id == pin.target.windowID }),
              let cover = windows[..<index].first(where: { $0.covers(windows[index]) }),
              // Accessibility leaves out a window that has just opened.
              !cover.hasTitle else { return }
        pin.isAskingForPopUp = true
        appMessaging.async { [native, weak self] in
            let isPopUp = native.isPopUp(pin.target, cover.frame)
            DispatchQueue.main.async {
                pin.isAskingForPopUp = false
                guard isPopUp else { return }
                pin.expectsCoverUntil = 0
                self?.refresh()
            }
        }
    }

    private func indicator(on windowID: CGWindowID, among windows: [OnScreenWindow]) -> CGRect? {
        guard let index = windows.firstIndex(where: { $0.id == windowID }) else { return nil }
        return windows[..<index].first { $0.isSharingIndicator(on: windows[index]) }?.frame
    }

    private func show(_ pin: Pin, at frame: CGRect, openings: [CGRect], takesClicks: Bool) {
        pin.isShown = true
        (pin.shownAt, pin.openings, pin.takesClicks) = (frame, openings, takesClicks)
        pin.picture.show(at: frame, openings: openings.filter(frame.intersects), takesClicks: takesClicks) { [appMessaging, native] in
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
                guard let self else { return }
                guard let answer else {
                    // An App busy opening a window answers once it is open.
                    let now = self.native.now()
                    if now < pin.expectsCoverUntil { pin.expectsCoverUntil = max(pin.expectsCoverUntil, now + Self.expectedCoverLifetime) }
                    return
                }
                if pin.anotherWindowHasFocus != answer {
                    pin.anotherWindowHasFocus = answer
                    self.refresh()
                } else if pin.needsNewerFocus, self.pinned(pin.target.windowID) === pin {
                    // Not `refresh()`, or two pins would ask for each other without end.
                    self.askForFocus(pin)
                }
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
                if madeWindow, let pin {
                    pin.expectsCoverUntil = self.native.now() + Self.expectedCoverLifetime
                    self.startExpecting()
                }
                self.stopResting()
                self.refresh()
                pin?.movesUntil = self.native.now() + Self.restingTime
                self.startExpecting()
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
        stopResting()
        observers = [
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ].map {
            NSWorkspace.shared.notificationCenter.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                self?.stopResting()
                self?.refresh()
            }
        }
        inputWatch = native.watchInput { [weak self] in self?.receive($0) }
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        inputWatch = nil
        expectingTimer?.invalidate()
        expectingTimer = nil
        commandMayStayDown = false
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
    /// macOS tells other Apps' titles only with Screen Recording allowed.
    var hasTitle = false

    /// Front to back, without fully transparent windows.
    static func current() -> [OnScreenWindow] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return list(windows as? [[String: Any]] ?? [])
    }

    static func list(_ windows: [[String: Any]]) -> [OnScreenWindow] {
        windows.compactMap { window in
            // With Stage Manager on, macOS lays a clear window of its own over
            // the window being dragged, for as long as that takes.
            guard window[kCGWindowOwnerName as String] as? String != "WindowManager", // Not localized: a process name
                  let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let processIdentifier = window[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = window[kCGWindowLayer as String] as? Int,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return OnScreenWindow(id: id, processIdentifier: processIdentifier, layer: layer, frame: frame,
                                  hasTitle: (window[kCGWindowName as String] as? String)?.isEmpty == false)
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

    /// Whether `point` is on this window, with nothing over it there.
    func isClicked(at point: CGPoint, among windows: [OnScreenWindow]) -> Bool {
        let clicked = Self.clicked(at: point, layer: layer, frame: frame, among: windows)
        return clicked.map { $0.id == id || $0.isSharingIndicator(on: self) } ?? false
    }

    /// Some Apps keep a clear overlay above everything, which is not clicked.
    static func clicked(at point: CGPoint, layer: Int, frame: CGRect, among windows: [OnScreenWindow]) -> OnScreenWindow? {
        windows.first { $0.frame.contains(point) && ($0.layer == layer || !$0.frame.contains(frame)) }
    }

    /// Among ordinary windows, for one that is in front of `window`.
    func covers(_ window: OnScreenWindow) -> Bool {
        layer == window.layer && frame.intersects(window.frame) && !isSharingIndicator(on: window)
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
        let covering = windows[..<index].filter { $0.covers(window) }
        if covering.contains(where: { $0.processIdentifier != window.processIdentifier }) {
            self = .covered(window.frame)
        } else if frontmost == window.processIdentifier {
            self = covering.isEmpty ? .inFront(window.frame) : .behindItsOwnApp(window.frame)
        } else {
            self = covering.isEmpty ? .uncovered(window.frame) : .covered(window.frame)
        }
    }
}

extension PinnedWindowVisibility {
    var frame: CGRect? {
        switch self {
        case .offScreen: return nil
        case .inFront(let frame), .behindItsOwnApp(let frame), .uncovered(let frame), .covered(let frame): return frame
        }
    }

    var isBehindItsOwnApp: Bool {
        if case .behindItsOwnApp = self { return true }
        return false
    }

    var isInFront: Bool {
        if case .inFront = self { return true }
        return false
    }
}

extension PinnedWindowInput {
    /// Whether this input may bring another window over `windows[index]`,
    /// which is a guess: at worst the picture shows for a moment.
    func mayCover(windowAt index: Int, among windows: [OnScreenWindow]) -> Bool {
        let window = windows[index]
        // A picture would hide a sheet or a pop-up that is open.
        let hasPopUp = windows[..<index].contains { $0.processIdentifier == window.processIdentifier && $0.covers(window) }
        switch self {
        case .command: return !hasPopUp
        case .button(let point, _):
            let clicked = OnScreenWindow.clicked(at: point, layer: window.layer, frame: window.frame, among: windows)
            guard let clicked, clicked.layer == window.layer else { return !hasPopUp }
            if window.isClicked(at: point, among: windows) { return false }
            return !(hasPopUp && clicked.processIdentifier == window.processIdentifier && clicked.covers(window)
                && windows.firstIndex(of: clicked)! < index)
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
        for notification in [kAXMovedNotification, kAXResizedNotification, kAXWindowMiniaturizedNotification,
                             kAXWindowDeminiaturizedNotification, kAXUIElementDestroyedNotification] {
            AXObserverAddNotification(created, target.element, notification as CFString, context)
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
