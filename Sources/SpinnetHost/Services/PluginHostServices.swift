import AppKit
import SpinnetCore

final class AppKitPluginHostServiceProvider {
    typealias Accessibility = HostAccessibility.Native
    private let accessibility: HostAccessibility

    init(accessibility: Accessibility = .init()) {
        self.accessibility = HostAccessibility(native: accessibility)
    }

    private let windowLock = NSLock()
    private let closedWindowSweep = DispatchQueue(label: "com.vulpsecula.Spinnet.closed-window-sweep", qos: .utility)
    /// The window a Plugin last read. Setting a frame applies only to it, and
    /// only while it is still focused, so a layout computed for one window is
    /// never applied to another that took focus in between.
    private var readWindow: AXUIElement?
    private var rememberedFrames = RememberedWindowFrames<AXWindowKey>()
    /// Told where a window ended up after a layout, Restore or full-screen
    /// change, so the Command's feedback shows on that screen. Called on the
    /// Command's queue, before its outcome is delivered.
    var onWindowPlaced: ((WindowRect) -> Void)?

    func isGranted(_ permission: PluginSystemPermission) -> Bool {
        switch permission {
        case .accessibility:
            return accessibility.native.trusted()
        case .screenRecording:
            // Preflight only: this never shows the system prompt. The prompt
            // comes from an explicit Enable Screen Recording action.
            return CGPreflightScreenCaptureAccess()
        }
    }

    func readFocusedWindow() throws -> FocusedWindow {
        let window = try focusedWindow()
        let frame = try frame(of: window)
        windowLock.withLock { readWindow = window }
        let screens = onMain {
            let strip = StageManagerStrip.current(primaryHeight: NSScreen.screens.first?.frame.maxY ?? 0)
            return NSScreen.screens.map { screen in
                let described = FocusedWindowScreen(frame: screen.frame, visibleFrame: screen.usableFrame)
                return strip?.excluded(from: described) ?? described
            }
        }
        guard let focused = FocusedWindowScreen.focusedWindow(frame, among: screens) else {
            throw PluginHostServiceError.unavailable("No display is available")
        }
        return focused
    }

    /// Moves the window last read, provided it is still focused. A window that
    /// refuses either half of the change fails before anything is set, a write
    /// that fails part-way restores the original frame, and no other window is
    /// tried.
    func setFocusedWindowFrame(_ frame: WindowRect) throws {
        let window = try focusedWindow()
        try refuseLayoutInFullScreen(window)
        let expected = windowLock.withLock { readWindow }
        guard let expected, CFEqual(expected, window) else {
            throw PluginHostServiceError.unavailable("The focused window changed after it was read")
        }
        let original = try self.frame(of: window)
        try replaceFrame(of: window, from: original, with: frame)
        // Remember the frame the window settled on, which may differ from the
        // one requested if the window clamped it, so the next layout can tell
        // whether the window is still where Spinnet put it.
        let applied = (try? self.frame(of: window)) ?? frame
        windowLock.withLock { rememberedFrames.recordMove(of: AXWindowKey(window), from: original, to: applied) }
        onWindowPlaced?(applied)
        // Checking every remembered window can wait on unresponsive
        // applications, so it happens after the layout, not before it.
        closedWindowSweep.async { [weak self] in self?.forgetClosedWindows() }
    }

    func restoreFocusedWindowFrame() throws {
        let window = try focusedWindow()
        try refuseLayoutInFullScreen(window)
        let key = AXWindowKey(window)
        let remembered = windowLock.withLock { rememberedFrames.frameToRestore(for: key) }
        guard let remembered else { throw PluginHostServiceError.nothingToRestore }
        let original = try self.frame(of: window)
        try replaceFrame(of: window, from: original, with: remembered)
        windowLock.withLock { rememberedFrames.forget(key) }
        onWindowPlaced?((try? self.frame(of: window)) ?? remembered)
    }

    /// Checks both halves are settable before changing anything, and puts
    /// `original` back if the window rejects the change part-way.
    private func replaceFrame(of window: AXUIElement, from original: WindowRect, with frame: WindowRect) throws {
        for attribute in [kAXPositionAttribute, kAXSizeAttribute] {
            let (error, settable) = accessibility.settable(window, attribute as CFString)
            guard error == .success, settable else {
                throw PluginHostServiceError.unavailable("The focused window cannot be moved or resized")
            }
        }
        guard apply(frame, to: window) else {
            _ = apply(original, to: window)
            throw PluginHostServiceError.failed("The focused window did not accept the new frame")
        }
    }

    /// Drops remembered frames for windows that no longer exist. Accessibility
    /// reports a closed window's element as invalid; a short timeout keeps an
    /// unresponsive application from stalling the request, and such a window
    /// is kept until it answers or ages out of the bound.
    private func forgetClosedWindows() {
        let windows = windowLock.withLock { rememberedFrames.windows }
        let closed = Set(windows.filter { key in
            _ = accessibility.timeout(key.element, 0.25)
            return accessibility.copy(key.element, kAXRoleAttribute as CFString).0 == .invalidUIElement
        })
        guard !closed.isEmpty else { return }
        windowLock.withLock { rememberedFrames.forget { closed.contains($0) } }
    }

    /// macOS's attribute for a window's full-screen state. AppKit windows
    /// support it, but it has no `kAX…` constant in the public headers.
    private static let fullScreenAttribute = "AXFullScreen" as CFString // Not localized: an Accessibility attribute

    func toggleFocusedWindowFullScreen() throws {
        let window = try focusedWindow()
        let (error, settable) = accessibility.settable(window, Self.fullScreenAttribute)
        guard let isFullScreen = fullScreenState(of: window), error == .success, settable else {
            throw PluginHostServiceError.unavailable("The focused window cannot enter or leave full screen")
        }
        let target = (isFullScreen ? kCFBooleanFalse : kCFBooleanTrue) as CFTypeRef
        guard accessibility.set(window, Self.fullScreenAttribute, target) == .success else {
            throw PluginHostServiceError.failed("The focused window did not change its full screen state")
        }
        if let frame = try? self.frame(of: window) { onWindowPlaced?(frame) }
    }

    func focusedWindowToPin() throws -> PinnedWindowTarget {
        let window = try focusedWindow()
        let frame = try frame(of: window)
        let rect = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
        guard let pid = accessibility.native.processIdentifier(window),
              let shown = OnScreenWindow.frontmost(of: pid, at: rect, among: OnScreenWindow.current()) else {
            throw PluginHostServiceError.failed("The focused window cannot be captured")
        }
        onWindowPlaced?(frame)
        return PinnedWindowTarget(windowID: shown.id, processIdentifier: pid, element: window, frame: rect)
    }

    /// Whether the App's focus is on a window of its own other than `target`.
    /// A sheet or a pop-up of `target` is not one. `nil` without an answer.
    func anotherWindowHasFocus(than target: PinnedWindowTarget) -> Bool? {
        let application = AXUIElementCreateApplication(target.processIdentifier)
        _ = accessibility.timeout(application, 0.25)
        guard let focused = elementAttribute(kAXFocusedWindowAttribute, of: application) else { return nil }
        guard !CFEqual(focused, target.element) else { return false }
        _ = accessibility.timeout(focused, 0.25)
        return accessibility.copy(focused, kAXSubroleAttribute as CFString).1 as? String == kAXStandardWindowSubrole
    }

    /// Whether no window of the App's own but `target` is at `frame`. Sheets
    /// and pop-ups are not among an App's windows.
    func isPopUp(at frame: CGRect, over target: PinnedWindowTarget) -> Bool {
        let application = AXUIElementCreateApplication(target.processIdentifier)
        _ = accessibility.timeout(application, 0.25)
        guard let windows = accessibility.copy(application, kAXWindowsAttribute as CFString).1 as? [AXUIElement] else { return false }
        return !windows.contains { window in
            guard !CFEqual(window, target.element) else { return false }
            guard let rect = try? self.frame(of: window) else { return true }
            return CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height).intersects(frame)
        }
    }

    func frame(of target: PinnedWindowTarget) -> CGRect? {
        _ = accessibility.timeout(target.element, 0.25)
        return (try? frame(of: target.element)).map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
    }

    func bringToFront(_ target: PinnedWindowTarget) {
        let application = AXUIElementCreateApplication(target.processIdentifier)
        _ = accessibility.set(target.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = accessibility.action(target.element, kAXRaiseAction as CFString)
        _ = accessibility.set(application, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    /// A frame layout would fight macOS full screen, which owns the window's
    /// frame until the window leaves it, so the layout is refused instead.
    private func refuseLayoutInFullScreen(_ window: AXUIElement) throws {
        if fullScreenState(of: window) == true {
            throw PluginHostServiceError.unavailable("The focused window is in full screen; leave full screen before choosing a layout")
        }
    }

    private func fullScreenState(of window: AXUIElement) -> Bool? {
        let (error, value) = accessibility.copy(window, Self.fullScreenAttribute)
        guard error == .success, let value, CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return CFBooleanGetValue((value as! CFBoolean))
    }

    private func apply(_ frame: WindowRect, to window: AXUIElement) -> Bool {
        var origin = CGPoint(x: frame.x, y: frame.y)
        var size = CGSize(width: frame.width, height: frame.height)
        guard let position = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else {
            return false
        }
        // Size, then position, then size again: a window moving to a smaller
        // display may clamp its size against the display it is leaving.
        return [
            accessibility.set(window, kAXSizeAttribute as CFString, extent),
            accessibility.set(window, kAXPositionAttribute as CFString, position),
            accessibility.set(window, kAXSizeAttribute as CFString, extent)
        ].allSatisfy { $0 == .success }
    }

    private func focusedWindow() throws -> AXUIElement {
        guard isGranted(.accessibility) else {
            throw PluginHostServiceError.systemPermissionDenied(.accessibility)
        }
        guard let window = FocusedWindowLookup.read(
            systemFocusedApplication: {
                self.elementAttribute(kAXFocusedApplicationAttribute, of: self.accessibility.native.systemWide)
            },
            frontmostProcessIdentifier: {
                self.onMain { self.accessibility.native.frontmost() }
            },
            applicationForProcessIdentifier: AXUIElementCreateApplication,
            focusedWindow: { self.elementAttribute(kAXFocusedWindowAttribute, of: $0) }
        ) else {
            throw PluginHostServiceError.unavailable("No focused window")
        }
        return window
    }

    private func frame(of window: AXUIElement) throws -> WindowRect {
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard let position = valueAttribute(kAXPositionAttribute, of: window),
              AXValueGetValue(position, .cgPoint, &origin),
              let extent = valueAttribute(kAXSizeAttribute, of: window),
              AXValueGetValue(extent, .cgSize, &size),
              size.width > 0, size.height > 0 else {
            throw PluginHostServiceError.unavailable("The focused window does not report its frame")
        }
        return WindowRect(x: origin.x, y: origin.y, width: size.width, height: size.height)
    }

    private func elementAttribute(_ attribute: String, of element: AXUIElement) -> AXUIElement? {
        let (error, value) = accessibility.copy(element, attribute as CFString)
        guard error == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func valueAttribute(_ attribute: String, of element: AXUIElement) -> AXValue? {
        let (error, value) = accessibility.copy(element, attribute as CFString)
        guard error == .success, let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }

    private func onMain<T>(_ work: () -> T) -> T {
        Thread.isMainThread ? work() : DispatchQueue.main.sync(execute: work)
    }

    func writeClipboard(_ text: String) throws {
        let pasteboard = NSPasteboard.general
        guard pasteboard.clearContents() != 0,
              pasteboard.setString(text, forType: .string) else {
            throw PluginHostServiceError.failed("Clipboard could not be updated")
        }
    }

    func openURL(_ url: URL) throws {
        guard onMain({ LinkOpener().open(url) }) else {
            throw PluginHostServiceError.failed("The link could not be opened")
        }
    }

    func openURL(_ url: URL, application: String) throws {
        guard onMain({ LinkOpener().open(url, application: application) }) else {
            throw PluginHostServiceError.failed("The App cannot open this URL")
        }
    }

    func openLocalPath(_ url: URL) throws {
        try checkOpening(url, in: nil)
        guard onMain({ NSWorkspace.shared.open(url) }) else {
            throw PluginHostServiceError.failed("The local file or folder could not be opened")
        }
    }

    private func checkOpening(_ url: URL, in application: String?) throws {
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else {
            throw PluginHostServiceError.pathNotFound("The local file or folder does not exist")
        }
        if let refusal = PluginFileOpening().refusal(toOpen: url, in: application) {
            throw PluginHostServiceError.unavailable(refusal)
        }
    }

    func openLocalPath(_ url: URL, application: String) throws {
        try checkOpening(url, in: application)
        guard onMain({ AppKitHostCommandAdapter().openPath(url.path, application: application) }) else {
            throw PluginHostServiceError.unavailable("The application is not available")
        }
    }
}

/// A window's identity for remembered frames. Accessibility elements compare
/// by the window they refer to rather than by reference, so two reads of the
/// same focused window produce equal keys.
struct AXWindowKey: Hashable {
    let element: AXUIElement

    init(_ element: AXUIElement) {
        self.element = element
    }

    static func == (lhs: AXWindowKey, rhs: AXWindowKey) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(element))
    }
}
