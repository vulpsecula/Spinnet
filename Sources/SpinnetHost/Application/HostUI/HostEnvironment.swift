import AppKit
import ObjectiveC

protocol HostEnvironmentKey {
    associatedtype Value
    static var defaultValue: Value { get }
}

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

    var textScale: CGFloat {
        get { self[HostTextSizeKey.self] }
        set { self[HostTextSizeKey.self] = newValue }
    }
}

private enum HostTextSizeKey: HostEnvironmentKey {
    static let defaultValue: CGFloat = 1
}

@MainActor private var environmentAssociation: UInt8 = 0

extension NSView {
    var hostEnvironment: HostEnvironment {
        var inherited: [ObjectIdentifier: Any] = [:]
        var ancestor = superview
        while let view = ancestor {
            inherited.merge(view.hostEnvironmentOverrides) { nearest, _ in nearest }
            ancestor = view.superview
        }
        return HostEnvironment(overrides: hostEnvironmentOverrides, inherited: inherited)
    }

    func updateHostEnvironment(_ change: (inout HostEnvironment) -> Void) {
        var environment = hostEnvironment
        change(&environment)
        objc_setAssociatedObject(self, &environmentAssociation, environment.overrides, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        notifyHostEnvironmentReaders()
    }

    private var hostEnvironmentOverrides: [ObjectIdentifier: Any] {
        objc_getAssociatedObject(self, &environmentAssociation) as? [ObjectIdentifier: Any] ?? [:]
    }

    func notifyHostEnvironmentReaders() {
        (self as? HostEnvironmentReading)?.hostEnvironmentDidChange()
        for subview in subviews {
            subview.notifyHostEnvironmentReaders()
        }
    }
}

/// A HostView tells itself and every reader inside it of a move. A reader that
/// is not a HostView must call hostEnvironmentDidChange() from
/// viewDidMoveToSuperview() and viewDidMoveToWindow() itself. Moving a plain
/// container inside the same window tells nobody: call
/// notifyHostEnvironmentReaders() on it afterwards.
@MainActor protocol HostEnvironmentReading: NSView {
    func hostEnvironmentDidChange()
}
