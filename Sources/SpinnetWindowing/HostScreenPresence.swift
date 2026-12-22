import AppKit

/// The one place Spinnet takes keyboard focus, activates another App, changes
/// its activation policy or puts something on screen that is not one of its
/// own Host windows.
///
/// A test run is headless: Host windows are still ordered in, keyed and given
/// sheets as usual, so a test sees real AppKit state, but the window server
/// draws them fully transparent, the user's mouse passes through them and
/// Spinnet never activates itself or another App, so the user's front App
/// keeps focus and nothing covers it. The packaged
/// app never loads XCTest, so it is never headless.
public enum HostScreenPresence {
    /// Set `SPINNET_TEST_WINDOWS_ON_SCREEN=1` to watch a test run's windows.
    /// A test that captures windows from the window server may also clear it
    /// before making them; a window keeps the mode it was made in.
    public static var isHeadless: Bool = NSClassFromString("XCTestCase") != nil
        && ProcessInfo.processInfo.environment["SPINNET_TEST_WINDOWS_ON_SCREEN"] != "1"

    /// Brings Spinnet in front of the App the user is in.
    public static func activateSpinnet() {
        guard !isHeadless else { return }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Hands focus to another App, such as the App text is pasted into.
    public static func activate(_ app: NSRunningApplication) {
        guard !isHeadless else { return }
        if #available(macOS 14, *) {
            app.activate()
        } else {
            app.activate(options: [])
        }
    }

    /// Changes whether Spinnet has a Dock icon and can become active. A test
    /// run keeps the policy the test process started with.
    @discardableResult
    public static func setActivationPolicy(_ policy: NSApplication.ActivationPolicy) -> Bool {
        guard !isHeadless else { return false }
        return NSApp.setActivationPolicy(policy)
    }

    /// The menu bar's Status Item. In a test run it occupies its place but
    /// draws nothing and takes no clicks.
    public static func makeStatusItem(withLength length: CGFloat) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: length)
        if isHeadless {
            item.button?.alphaValue = 0
            item.button?.window?.ignoresMouseEvents = true
        }
        return item
    }

    /// Shows a popover. Its window belongs to AppKit, so in a test run it is
    /// made transparent before the window server draws it.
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

    /// Makes an AppKit-owned window, such as an alert's, transparent and
    /// click-through in a test run. Host windows do this themselves.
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
