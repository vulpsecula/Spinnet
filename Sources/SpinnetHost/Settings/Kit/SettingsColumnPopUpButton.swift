import AppKit

/// A glass-white pop-up with a title and a trailing caret at a fixed column width.
final class SettingsColumnPopUpButton: PluginLibraryButton {
    private let valueLabel: HostLabel

    var value: String {
        get { valueLabel.text }
        set { valueLabel.text = newValue }
    }

    init(label: String, width: CGFloat, icon: LucideIcon? = nil, value: String = "") {
        valueLabel = HostLabel(value, style: icon == nil ? HostStyle.Settings.Font.bodyRegular : HostStyle.Settings.Font.body)
        valueLabel.lineLimit = 1
        valueLabel.accessibilityKind = .hidden
        let caret = PluginLibraryGlyphView(.chevronsUpDown, size: 12, color: HostStyle.Chrome.secondary)
        let leading: [NSView] = icon.map { [PluginLibraryGlyphView($0, size: 15, color: HostStyle.Chrome.label)] } ?? []
        let capsule = PluginLibraryCapsule(leading + [valueLabel, caret], spacing: HostStyle.Settings.popUpGap,
                                           padding: HostStyle.Settings.popUpPadding, height: HostStyle.Settings.Control.sm,
                                           width: width, cornerRadius: HostStyle.Settings.Radius.sm)
        capsule.parts.fillsChild = leading.count
        capsule.stretchesContent = true
        capsule.fill = { HostStyle.Settings.buttonGlass }
        capsule.border = { HostStyle.Settings.cardLine }
        capsule.shadowTint = { HostStyle.faded(HostStyle.Chrome.shadow, 0.08) }
        super.init(title: label, content: capsule)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    override func accessibilityValue() -> Any? { value }
    override var isEnabled: Bool {
        didSet { content.alphaValue = isEnabled ? 1 : 0.45 }
    }
}
