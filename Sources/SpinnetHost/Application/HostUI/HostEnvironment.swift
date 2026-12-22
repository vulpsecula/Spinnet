import AppKit
import ObjectiveC

/// A value handed down the view tree, as SwiftUI's environment does: a key
/// with a default, overridden for a view and everything inside it.
protocol HostEnvironmentKey {
    associatedtype Value
    static var defaultValue: Value { get }
}

/// The values a view sees.
struct HostEnvironment {
    fileprivate var overrides: [ObjectIdentifier: Any] = [:]
    fileprivate var inherited: [ObjectIdentifier: Any] = [:]

    subscript<Key: HostEnvironmentKey>(key: Key.Type) -> Key.Value {
        get {
            let id = ObjectIdentifier(key)
            return (overrides[id] as? Key.Value) ?? (inherited[id] as? Key.Value) ?? Key.defaultValue
        }
        set { overrides[ObjectIdentifier(key)] = newValue }
    }

    /// Text Size: 1 everywhere except the Settings window.
    var textScale: CGFloat {
        get { self[HostTextSizeKey.self] }
        set { self[HostTextSizeKey.self] = newValue }
    }

    /// The content is in a panel the user sized.
    var pluginPanelFills: Bool {
        get { self[PluginPanelFillsKey.self] }
        set { self[PluginPanelFillsKey.self] = newValue }
    }
}

private enum PluginPanelFillsKey: HostEnvironmentKey {
    static let defaultValue = false
}

private enum HostTextSizeKey: HostEnvironmentKey {
    static let defaultValue: CGFloat = 1
}

@MainActor private var environmentAssociation: UInt8 = 0

extension NSView {
    /// What this view sees: the overrides set on it and its superviews,
    /// nearest first, over each key's default.
    var hostEnvironment: HostEnvironment {
        var inherited: [ObjectIdentifier: Any] = [:]
        var ancestor = superview
        while let view = ancestor {
            inherited.merge(view.hostEnvironmentOverrides) { nearest, _ in nearest }
            ancestor = view.superview
        }
        return HostEnvironment(overrides: hostEnvironmentOverrides, inherited: inherited)
    }

    /// Overrides values for this view and everything inside it, then tells
    /// every HostEnvironmentReading view inside (this one included).
    func updateHostEnvironment(_ change: (inout HostEnvironment) -> Void) {
        var environment = hostEnvironment
        change(&environment)
        objc_setAssociatedObject(self, &environmentAssociation, environment.overrides, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        notifyHostEnvironmentReaders()
    }

    private var hostEnvironmentOverrides: [ObjectIdentifier: Any] {
        objc_getAssociatedObject(self, &environmentAssociation) as? [ObjectIdentifier: Any] ?? [:]
    }

    /// Tells every HostEnvironmentReading view in this subtree, this one
    /// included, that its environment may have changed.
    func notifyHostEnvironmentReaders() {
        (self as? HostEnvironmentReading)?.hostEnvironmentDidChange()
        for subview in subviews {
            subview.notifyHostEnvironmentReaders()
        }
    }
}

/// A view that draws from the environment.
///
/// A HostView hears of every move: from viewDidMoveToSuperview() it tells
/// itself and every reader inside it (unless it is entering a window, where
/// each view hears it in turn), and from viewDidMoveToWindow() it tells
/// itself. A reader that is not a HostView calls hostEnvironmentDidChange()
/// from those two itself. Moving a plain container inside the same window
/// tells nobody: call notifyHostEnvironmentReaders() on it afterwards.
@MainActor protocol HostEnvironmentReading: NSView {
    /// The environment this view sees may have changed: an override above
    /// it changed, or it moved to another place in the tree.
    func hostEnvironmentDidChange()
}
