import AppKit

/// The only place that takes keyboard focus, activates an App, changes the
/// activation policy or shows a window that is not a Host window: under XCTest
/// all of these must stay invisible and leave the user's front App alone.
public enum HostScreenPresence {
    public static let isRunningTests = NSClassFromString("XCTestCase") != nil
    public static var isHeadless: Bool = isRunningTests
        && ProcessInfo.processInfo.environment["SPINNET_TEST_WINDOWS_ON_SCREEN"] != "1"

    public static func requestAccessibility() {
        guard !isRunningTests else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    public static func requestScreenCapture() -> Bool {
        !isRunningTests && CGRequestScreenCaptureAccess()
    }

    public static func activateSpinnet() {
        guard !isHeadless else { return }
        NSApp.activate(ignoringOtherApps: true)
    }

    public static func activate(_ app: NSRunningApplication) {
        guard !isHeadless else { return }
        if #available(macOS 14, *) {
            app.activate()
        } else {
            app.activate(options: [])
        }
    }

    @discardableResult
    public static func setActivationPolicy(_ policy: NSApplication.ActivationPolicy) -> Bool {
        guard !isHeadless else { return false }
        return NSApp.setActivationPolicy(policy)
    }

    public static func makeStatusItem(withLength length: CGFloat) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: length)
        if isHeadless {
            item.button?.alphaValue = 0
            item.button?.window?.ignoresMouseEvents = true
        }
        return item
    }

    public static func show(_ popover: NSPopover, relativeTo rect: NSRect, of view: NSView,
                            preferredEdge: NSRectEdge) {
        if isHeadless { popover.animates = false }
        popover.show(relativeTo: rect, of: view, preferredEdge: preferredEdge)
        if let window = popover.contentViewController?.view.window { conceal(window) }
    }

    /// Shows an alert as a sheet. AppKit draws it in a glass window it makes
    /// here and animates before returning, for about 0.3 s. A test run hides
    /// that window in the same transaction that puts it on screen, so it never
    /// takes a click.
    public static func beginSheet(_ alert: NSAlert, for window: NSWindow,
                                  completionHandler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        guard isHeadless else {
            alert.beginSheetModal(for: window, completionHandler: completionHandler)
            return
        }
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        alert.beginSheetModal(for: window, completionHandler: completionHandler)
        hideAppKitWindows()
        NSAnimationContext.endGrouping()
        CATransaction.flush()
    }

    static func conceal(_ window: NSWindow) {
        guard isHeadless else { return }
        concealAppKitWindows
        hide(window)
    }

    /// AppKit makes windows of its own that no code here is handed, such as
    /// the glass window that shows an alert. In a headless run every turn of
    /// the main run loop hides the ones that are up. Made once, by the first
    /// Host window or concealed window.
    static let concealAppKitWindows: Void = {
        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity([.entry, .beforeTimers, .beforeWaiting]).rawValue, true, 0
        ) { _, _ in
            hideAppKitWindows()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }()

    private static func hideAppKitWindows() {
        guard isHeadless, let app = NSApp else { return }
        for window in app.windows where !(window is HostWindow || window is HostPanel || window is HostFeedbackPanel) {
            hide(window)
        }
    }

    private static func hide(_ window: NSWindow) {
        if window.alphaValue != 0 { window.alphaValue = 0 }
        if !window.ignoresMouseEvents { window.ignoresMouseEvents = true }
    }
}
