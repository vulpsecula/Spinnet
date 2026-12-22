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
/// draws the sheet at that opacity. AppKit's own order-in and order-out
/// animations draw the window opaque, so they are off too.
private struct HostWindowOpacity {
    let isHeadless = HostScreenPresence.isHeadless
    var requested: CGFloat = 1

    func drawn(_ value: CGFloat) -> CGFloat { isHeadless ? 0 : value }
    func animation(_ value: NSWindow.AnimationBehavior) -> NSWindow.AnimationBehavior { isHeadless ? .none : value }
}

/// Base for every Host-owned window. Subclasses customize their content and
/// interaction without being able to override the Desktop constraint or a
/// headless test run's transparency.
open class HostWindow: NSWindow {
    fileprivate var opacity = HostWindowOpacity()

    public override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask,
                         backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        super.collectionBehavior = HostDesktopPolicy.behavior(super.collectionBehavior)
        // Through the overrides: drawn transparent, never animated.
        if opacity.isHeadless { alphaValue = 1; animationBehavior = .none }
    }

    public final override var collectionBehavior: NSWindow.CollectionBehavior {
        get { super.collectionBehavior }
        set { super.collectionBehavior = HostDesktopPolicy.behavior(newValue) }
    }

    public final override var alphaValue: CGFloat {
        get { super.alphaValue }
        set { opacity.requested = newValue; super.alphaValue = opacity.drawn(newValue) }
    }

    public final override var animationBehavior: NSWindow.AnimationBehavior {
        get { super.animationBehavior }
        set { super.animationBehavior = opacity.animation(newValue) }
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        performHostCloseKeyEquivalent(with: event) || super.performKeyEquivalent(with: event)
    }
}

/// The same Desktop constraint for panels, including non-activating panels
/// shown over a full-screen App. Pinning changes level, never Desktop scope.
open class HostPanel: NSPanel {
    fileprivate var opacity = HostWindowOpacity()

    public override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask,
                         backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        super.collectionBehavior = HostDesktopPolicy.behavior(super.collectionBehavior).union(.fullScreenAuxiliary)
        // Through the overrides: drawn transparent, never animated.
        if opacity.isHeadless { alphaValue = 1; animationBehavior = .none }
    }

    public final override var collectionBehavior: NSWindow.CollectionBehavior {
        get { super.collectionBehavior }
        set { super.collectionBehavior = HostDesktopPolicy.behavior(newValue) }
    }

    public final override var alphaValue: CGFloat {
        get { super.alphaValue }
        set { opacity.requested = newValue; super.alphaValue = opacity.drawn(newValue) }
    }

    public final override var animationBehavior: NSWindow.AnimationBehavior {
        get { super.animationBehavior }
        set { super.animationBehavior = opacity.animation(newValue) }
    }

    open override func performKeyEquivalent(with event: NSEvent) -> Bool {
        performHostCloseKeyEquivalent(with: event) || super.performKeyEquivalent(with: event)
    }
}

public extension NSWindow {
    /// The opacity the Host's code last gave the window. It is `alphaValue`
    /// except in a headless test run, where a Host window is drawn at 0.
    var requestedAlphaValue: CGFloat {
        if let window = self as? HostWindow, window.opacity.isHeadless { return window.opacity.requested }
        if let panel = self as? HostPanel, panel.opacity.isHeadless { return panel.opacity.requested }
        return alphaValue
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
        return panel
    }
}
