import AppKit

/// A plain Open Menu button backed by the same cell used by the Settings kit.
final class OpenMenuPlainButton: NSButton {
    let artwork: NSView
    private let fixedSize: NSSize?
    private let onPress: () -> Void

    init(title: String, artwork: NSView, size: NSSize? = nil, onPress: @escaping () -> Void) {
        self.artwork = artwork
        fixedSize = size
        self.onPress = onPress
        super.init(frame: .zero)
        installSettingsCell(title: title, action: #selector(press)) { [weak self] in self?.updateOpacity() }
        addSubview(artwork)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { fixedSize ?? artwork.intrinsicContentSize }
    override var isEnabled: Bool { didSet { updateOpacity() } }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        case .enabled: return NSNumber(value: isEnabled)
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        let size = artwork.intrinsicContentSize
        artwork.frame = NSRect(x: pixelRounded((bounds.width - size.width) / 2),
                               y: pixelRounded((bounds.height - size.height) / 2),
                               width: size.width, height: size.height)
    }

    private func updateOpacity() {
        artwork.alphaValue = isEnabled ? (isHighlighted ? 0.75 : 1) : 0.5
    }

    @objc private func press() { if isEnabled { onPress() } }
}
