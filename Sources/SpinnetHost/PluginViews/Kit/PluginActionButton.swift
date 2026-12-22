import AppKit

/// SwiftUI's pluginActionButton(prominent:) around an action's label: a
/// native bordered button, large, capsule-shaped where the system offers
/// it (macOS 14 and later), the prominent one in the accent. Its label is
/// the title, then the insertion target in the secondary colour, then the
/// shortcut chip, 4 points apart (the Detail and Actions board).
final class PluginActionButton: NSButton, HostEnvironmentReading {
    var prominent: Bool { didSet { updateStyle() } }
    /// SwiftUI's keyboardShortcut: a key with modifiers, or Return for the
    /// default action. nil for none.
    var shortcut: (key: String, modifiers: NSEvent.ModifierFlags)? {
        didSet {
            keyEquivalent = shortcut?.key == "return" ? "\r" : shortcut?.key ?? ""
            keyEquivalentModifierMask = shortcut?.modifiers ?? []
        }
    }
    var actionHandler: () -> Void

    private let titleLabel: HostLabel
    private let targetLabel: HostLabel?
    private let chip: PluginShortcutChipView?
    static let labelSpacing: CGFloat = 4
    private var spacing: CGFloat { Self.labelSpacing }
    private var helpText: String?

    init(title: String, target: String? = nil, shortcutChip: String? = nil, prominent: Bool = false,
         action: @escaping () -> Void) {
        titleLabel = HostLabel(title)
        targetLabel = target.map { HostLabel($0, color: .secondaryLabelColor) }
        chip = shortcutChip.map { PluginShortcutChipView(text: $0) }
        self.prominent = prominent
        actionHandler = action
        super.init(frame: .zero)
        cell = PluginActionCell(textCell: title)
        self.title = title
        bezelStyle = .push
        controlSize = .large
        isBordered = true
        setButtonType(.momentaryPushIn)
        self.target = self
        self.action = #selector(performHostAction)
        keyEquivalentModifierMask = []
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        setAccessibilityLabel([title, target].compactMap { $0 }.joined(separator: ", "))
        for view in labelViews {
            if let label = view as? HostLabel {
                label.lineLimit = 1
                label.accessibilityKind = .hidden
                // A native bordered button draws its label unsnapped.
                label.quantizesGlyphs = false
            }
            addSubview(view)
        }
        chip?.quantizesGlyphs = false
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var labelViews: [NSView] { [titleLabel, targetLabel, chip].compactMap { $0 } }

    private var labelSize: NSSize {
        let sizes = labelViews.map(\.intrinsicContentSize)
        return NSSize(width: sizes.map(\.width).reduce(0, +) + CGFloat(sizes.count - 1) * spacing,
                      height: sizes.map(\.height).max() ?? 0)
    }

    override var title: String {
        didSet {
            titleLabel.text = title
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    override var isEnabled: Bool { didSet { updateStyle() } }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: labelSize.width + 28, height: max(28, labelSize.height + 8))
    }

    override func layout() {
        super.layout()
        var x = pixelRounded((bounds.width - labelSize.width) / 2)
        for view in labelViews {
            let size = view.intrinsicContentSize
            view.frame = NSRect(x: x, y: pixelRounded((bounds.height - size.height) / 2),
                                width: size.width, height: size.height)
            x += size.width + spacing
        }
    }

    /// Its layout follows the pixel grid of the screen it is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        notifyHostEnvironmentReaders()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            hostEnvironmentDidChange()
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowKeyStateChanged),
                                                       name: name, object: window)
            }
        }
        updateStyle()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window {
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                NotificationCenter.default.removeObserver(self, name: name, object: window)
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStyle()
    }

    func hostEnvironmentDidChange() {
        for case let view as HostEnvironmentReading in labelViews { view.hostEnvironmentDidChange() }
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value, .title: return nil
        case .help: return accessibilityHelp()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { nil }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityHelp() -> String? { helpText }
    override func setAccessibilityHelp(_ help: String?) { helpText = help }

    override func accessibilityFrame() -> NSRect {
        window.map { $0.convertToScreen(convert(bounds, to: nil)) } ?? .zero
    }

    private func updateStyle() {
        bezelColor = prominent ? .controlAccentColor : nil
        // Disabled, SwiftUI dims only the button's own foreground: the title
        // takes the disabled text colour, while the target and the chip,
        // styled .secondary, keep their colours.
        let accentTitle = prominent && (window?.isKeyWindow ?? false)
        titleLabel.textColor = !isEnabled ? .disabledControlTextColor
            : accentTitle ? .alternateSelectedControlTextColor : .labelColor
        needsDisplay = true
    }

    @objc private func windowKeyStateChanged() { updateStyle() }

    @objc private func performHostAction() {
        if isEnabled { actionHandler() }
    }
}

private final class PluginActionCell: NSButtonCell {
    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in controlView: NSView) -> NSRect {
        frame
    }
}
