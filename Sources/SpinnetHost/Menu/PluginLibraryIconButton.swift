import AppKit

/// The panel's small icon-only action in a quiet well on hover.
final class PluginLibraryIconButton: PluginLibraryToolButton {
    init(icon: PhosphorIcon, label: String, action: @escaping () -> Void) {
        super.init(icon: icon, label: label, size: 26, quiet: true, action: action)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}
