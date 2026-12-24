import AppKit

/// Desktop scope is a Host invariant, independent of floating, pinning,
/// keyboard focus and window content. Preserve those choices while keeping
/// each window on one Desktop; explicit activation may move it to the current one.
private enum HostDesktopPolicy {
    static func behavior(_ requested: NSWindow.CollectionBehavior) -> NSWindow.CollectionBehavior {
        requested.subtracting(.canJoinAllSpaces).union(.moveToActiveSpace)
    }
}

private extension NSWindow {
    func performHostCloseKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard styleMask.contains(.closable),
              modifiers == .command,
              event.charactersIgnoringModifiers?.lowercased() == "w" else {
            return false
        }

        performClose(nil)
        return true
    }
}

/// In a headless test run (`HostScreenPresence`) the window server draws a
/// Host window fully transparent whatever opacity its code asks for, and
/// `alphaValue` reports what is drawn: AppKit's sheet animation reads it and
/// draws the sheet at that concealment. AppKit's own order-in and order-out
/// animations draw the window opaque, so they are off too. The user's mouse
/// passes through the window as well: a transparent window still takes clicks,
/// and shows the wait cursor while the test is busy. Events a test sends to
/// the window itself arrive as usual.
private struct HostWindowConcealment {
    let isHeadless = HostScreenPresence.isHeadless
    var requested: CGFloat = 1
    var requestedIgnoresMouse = false

    init() { if isHeadless { HostScreenPresence.concealAppKitWindows } }

    func drawn(_ value: CGFloat) -> CGFloat { isHeadless ? 0 : value }
    func animation(_ value: NSWindow.AnimationBehavior) -> NSWindow.AnimationBehavior { isHeadless ? .none : value }
    /// Where the user's pointer is says nothing about a test, so in a headless
    /// run it is far from every Host window: a view that reads it would show
    /// hover whenever the user's pointer was over the transparent window.
    func pointer(_ value: NSPoint) -> NSPoint { isHeadless ? NSPoint(x: -100_000, y: -100_000) : value }
}

/// A view that takes keyboard focus when it is clicked, as text input and
/// lists do: recorders, the Menu. Every other view keeps keyboard focus
/// where it was on a click, so a clicked button, switch or disclosure shows
/// no focus ring; Tab and VoiceOver still reach it.
public protocol HostClickFocusable: NSView {}

/// The click rule for keyboard focus, applied by every Host window.
public enum HostClickFocus {
    private static let pointerEvents: Set<NSEvent.EventType> = [
        .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp
    ]
    /// A focus change this soon after a press in the window is the press's.
    static let pressWindow: TimeInterval = 1

    /// Whether `window` may give `responder` keyboard focus now.
    public static func allows(_ responder: NSResponder?, in window: NSWindow,
                              event: NSEvent? = NSApp.currentEvent,
                              now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard let view = responder as? NSView, let event, event.window === window,
              pointerEvents.contains(event.type), now - event.timestamp < pressWindow else { return true }
        switch view {
        case is HostClickFocusable, is NSText, is NSTableView, is NSCollectionView: return true
        case let field as NSTextField: return field.isEditable || field.isSelectable
        default: return false
        }
    }
}

/// Base for every Host-owned window. Subclasses customize their content and
/// interaction without being able to override the Desktop constraint or a
/// headless test run's transparency.
open class HostWindow: NSWindow {
    fileprivate var concealment = HostWindowConcealment()

    public override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask,
                         backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        super.collectionBehavior = HostDesktopPolicy.behavior(super.collectionBehavior)
        // Through the overrides: drawn transparent, never animated or clicked.
        if concealment.isHeadless { alphaValue = 1; animationBehavior = .none; ignoresMouseEvents = false }
    }

    public final override var collectionBehavior: NSWindow.CollectionBehavior {
        get { super.collectionBehavior }
        set { super.collectionBehavior = HostDesktopPolicy.behavior(newValue) }
    }

    public final override var alphaValue: CGFloat {
        get { super.alphaValue }
        set { concealment.requested = newValue; super.alphaValue = concealment.drawn(newValue) }
    }

    public final override var ignoresMouseEvents: Bool {
        get { super.ignoresMouseEvents }
        set {
            concealment.requestedIgnoresMouse = newValue
            super.ignoresMouseEvents = concealment.isHeadless || newValue
        }
    }

    public final override var animationBehavior: NSWindow.AnimationBehavior {
        get { super.animationBehavior }
        set { super.animationBehavior = concealment.animation(newValue) }
    }

    public final override var mouseLocationOutsideOfEventStream: NSPoint {
        concealment.pointer(super.mouseLocationOutsideOfEventStream)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        performHostCloseKeyEquivalent(with: event) || super.performKeyEquivalent(with: event)
    }

    open override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        HostClickFocus.allows(responder, in: self) && super.makeFirstResponder(responder)
    }
}

/// The same Desktop constraint for panels, including non-activating panels
/// shown over a full-screen App. Pinning changes level, never Desktop scope.
open class HostPanel: NSPanel {
    fileprivate var concealment = HostWindowConcealment()

    public override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask,
                         backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        super.collectionBehavior = HostDesktopPolicy.behavior(super.collectionBehavior).union(.fullScreenAuxiliary)
        // Through the overrides: drawn transparent, never animated or clicked.
        if concealment.isHeadless { alphaValue = 1; animationBehavior = .none; ignoresMouseEvents = false }
    }

    public final override var collectionBehavior: NSWindow.CollectionBehavior {
        get { super.collectionBehavior }
        set { super.collectionBehavior = HostDesktopPolicy.behavior(newValue) }
    }

    public final override var alphaValue: CGFloat {
        get { super.alphaValue }
        set { concealment.requested = newValue; super.alphaValue = concealment.drawn(newValue) }
    }

    public final override var ignoresMouseEvents: Bool {
        get { super.ignoresMouseEvents }
        set {
            concealment.requestedIgnoresMouse = newValue
            super.ignoresMouseEvents = concealment.isHeadless || newValue
        }
    }

    public final override var animationBehavior: NSWindow.AnimationBehavior {
        get { super.animationBehavior }
        set { super.animationBehavior = concealment.animation(newValue) }
    }

    public final override var mouseLocationOutsideOfEventStream: NSPoint {
        concealment.pointer(super.mouseLocationOutsideOfEventStream)
    }

    open override func performKeyEquivalent(with event: NSEvent) -> Bool {
        performHostCloseKeyEquivalent(with: event) || super.performKeyEquivalent(with: event)
    }

    open override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        HostClickFocus.allows(responder, in: self) && super.makeFirstResponder(responder)
    }
}

/// The one Host surface that belongs to no single Desktop: the toast and
/// Action feedback chip (DESIGN.md, Action feedback). It floats over every
/// app's windows, full-screen Spaces included, on whichever Desktop is in
/// front, stays put while Desktops change, and never joins window cycling
/// or takes focus. Its level and Desktop scope are fixed here.
public final class HostFeedbackPanel: NSPanel {
    fileprivate var concealment = HostWindowConcealment()

    public static let feedbackLevel = NSWindow.Level.statusBar
    public static let feedbackBehavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle
    ]

    public init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                   defer: false)
        super.collectionBehavior = Self.feedbackBehavior
        super.level = Self.feedbackLevel
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        // Through the overrides: drawn transparent, never animated or clicked.
        if concealment.isHeadless { alphaValue = 1; animationBehavior = .none; ignoresMouseEvents = false }
    }

    public override var alphaValue: CGFloat {
        get { super.alphaValue }
        set { concealment.requested = newValue; super.alphaValue = concealment.drawn(newValue) }
    }

    public override var ignoresMouseEvents: Bool {
        get { super.ignoresMouseEvents }
        set {
            concealment.requestedIgnoresMouse = newValue
            super.ignoresMouseEvents = concealment.isHeadless || newValue
        }
    }

    public override var animationBehavior: NSWindow.AnimationBehavior {
        get { super.animationBehavior }
        set { super.animationBehavior = concealment.animation(newValue) }
    }

    public override var collectionBehavior: NSWindow.CollectionBehavior {
        get { super.collectionBehavior }
        set { super.collectionBehavior = Self.feedbackBehavior }
    }

    public override var level: NSWindow.Level {
        get { super.level }
        set { super.level = Self.feedbackLevel }
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }
}

public extension NSWindow {
    /// The opacity the Host's code last gave the window. It is `alphaValue`
    /// except in a headless test run, where a Host window is drawn at 0.
    var requestedAlphaValue: CGFloat {
        if let window = self as? HostWindow, window.concealment.isHeadless { return window.concealment.requested }
        if let panel = self as? HostPanel, panel.concealment.isHeadless { return panel.concealment.requested }
        if let panel = self as? HostFeedbackPanel, panel.concealment.isHeadless { return panel.concealment.requested }
        return alphaValue
    }

    /// Whether the Host's code last let clicks through the window. It is
    /// `ignoresMouseEvents` except in a headless test run, where the user's
    /// mouse passes through every Host window.
    var requestedIgnoresMouseEvents: Bool {
        if let window = self as? HostWindow, window.concealment.isHeadless { return window.concealment.requestedIgnoresMouse }
        if let panel = self as? HostPanel, panel.concealment.isHeadless { return panel.concealment.requestedIgnoresMouse }
        if let panel = self as? HostFeedbackPanel, panel.concealment.isHeadless { return panel.concealment.requestedIgnoresMouse }
        return ignoresMouseEvents
    }
}

/// Applies the same Desktop policy at the construction boundary of
/// AppKit-owned native dialogs.
public enum HostDialogs {
    public static func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.window.collectionBehavior = HostDesktopPolicy.behavior(alert.window.collectionBehavior)
        HostScreenPresence.conceal(alert.window)
        return alert
    }

    public static func makeOpenPanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.collectionBehavior = HostDesktopPolicy.behavior(panel.collectionBehavior)
        HostScreenPresence.conceal(panel)
        return panel
    }
}
