import AppKit

/// The native controls and type styles shared by the history and detail windows.
enum ClipboardHistoryControls {
    static let body = HostStyle.Settings.Font.body
    static let callout = HostStyle.Settings.Font.bodySm
    static let caption = HostStyle.Settings.Font.bodySm

    static func label(_ text: String = "", style: HostTextStyle = body, color: NSColor = .secondaryLabelColor,
                      lines: Int? = 1) -> HostLabel {
        let label = HostLabel(text, style: style, color: color)
        label.lineLimit = lines
        return label
    }

    static func spinner(small: Bool = true) -> NSProgressIndicator {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = small ? .small : .regular
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.startAnimation(nil)
        return spinner
    }

    static func symbol(_ name: String, size: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular))
    }

    /// The symbol inside clear margins, to place it in an image-leading
    /// button where SwiftUI's Label puts it: further from the title, and
    /// higher.
    static func symbol(_ name: String, size: CGFloat, margins: NSEdgeInsets) -> NSImage? {
        guard let symbol = symbol(name, size: size) else { return nil }
        let image = NSImage(size: NSSize(width: margins.left + symbol.size.width + margins.right,
                                         height: margins.top + symbol.size.height + margins.bottom),
                            flipped: true) { _ in
            symbol.draw(in: NSRect(origin: NSPoint(x: margins.left, y: margins.top), size: symbol.size))
            return true
        }
        image.isTemplate = true
        return image
    }

    static func smallProgress() -> NSView {
        let view = ClipboardHistoryProgressView()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.busyIndicator)
        view.setAccessibilityValue(0)
        return view
    }

    static func divider() -> NSView { ClipboardHistoryDivider() }

    static func accessibilityFrame(of view: NSView, rect: NSRect? = nil) -> NSRect {
        view.window.map { $0.convertToScreen(view.convert(rect ?? view.bounds, to: nil)) } ?? .zero
    }

    static func titleBar(_ title: String, close: @escaping () -> Void) -> HostTitleBar {
        let bar = HostTitleBar(title: title, closeLabel: localized("Close"), closeHelp: localized("Close"))
        bar.onClose = close
        return bar
    }

    /// Places a view at `x`, centred on `centerY`, with its origin on the
    /// pixel grid, as SwiftUI rounds each frame.
    static func place(_ view: NSView, x: CGFloat, centerY: CGFloat, size: NSSize? = nil) {
        let size = size ?? view.intrinsicContentSize
        let grid = view.superview ?? view
        view.frame = NSRect(x: grid.pixelRounded(x), y: grid.pixelRounded(centerY - size.height / 2),
                            width: max(0, size.width), height: size.height)
    }

    static func placeTrailing(_ views: [NSView], edge: CGFloat, centerY: CGFloat, spacing: CGFloat) -> CGFloat {
        var x = edge
        for view in views.reversed() {
            let size = view.intrinsicContentSize
            x -= size.width
            place(view, x: x, centerY: centerY, size: size)
            x -= spacing
        }
        return x
    }
}

private final class ClipboardHistoryProgressView: HostView {
    private let indicator = ClipboardHistoryControls.spinner()

    override init() {
        super.init()
        addSubview(indicator)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        indicator.frame = bounds
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role { return NSAccessibility.Role.busyIndicator.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }
}

private final class ClipboardHistoryDivider: NSView {
    override func draw(_ dirtyRect: NSRect) {
        HostStyle.quietFill(0.1).setFill()
        bounds.fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

final class ClipboardHistoryDecorativeImage: NSImageView {
    override func isAccessibilityElement() -> Bool { false }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? { nil }
}

final class ClipboardHistoryButton: NSButton {
    var onPress: () -> Void
    var accessibleName: String?
    var accessibleRole: NSAccessibility.Role = .button
    private let shortcut: String
    private let shortcutModifiers: NSEvent.ModifierFlags
    var accessibleHelp: String?
    var isPrimary = false { didSet { needsDisplay = true } }
    var isCircular = false { didSet { needsDisplay = true } }
    var preferredSize: NSSize? { didSet { invalidateIntrinsicContentSize() } }

    init(_ title: String = "", small: Bool = false, image: NSImage? = nil, help: String? = nil,
         key: String = "", modifiers: NSEvent.ModifierFlags = .command, action: @escaping () -> Void) {
        onPress = action
        accessibleName = title
        accessibleHelp = help
        shortcut = key
        shortcutModifiers = modifiers
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        focusRingType = .none
        controlSize = small ? .small : .regular
        font = HostStyle.Settings.Font.bodyStrong.nsFont(scale: 1)
        image?.accessibilityDescription = ""
        self.image = image
        imagePosition = image == nil ? .noImage : (title.isEmpty ? .imageOnly : .imageLeading)
        toolTip = help
        target = self
        self.action = #selector(press)
        setAccessibilityElement(true)
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        if let preferredSize { return preferredSize }
        let titleWidth = ceil((title as NSString).size(withAttributes: [.font: font ?? HostStyle.Font.body]).width)
        let imageWidth = image?.size.width ?? 0
        if !isBordered {
            let lineHeight = ceil((font ?? HostStyle.Font.body).pointSize + 4)
            return NSSize(width: titleWidth + imageWidth, height: max(16, lineHeight))
        }
        let width = title.isEmpty ? HostStyle.buttonHeight : titleWidth + imageWidth + 2 * HostStyle.Settings.Space.s3
        return NSSize(width: width, height: HostStyle.buttonHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = isCircular ? min(bounds.width, bounds.height) / 2 : HostStyle.Settings.Radius.sm
        if isBordered {
            let fill: NSColor = isPrimary ? HostStyle.accent : (isCircular ? HostStyle.panelButtonFill : HostStyle.Settings.fill)
            HostStyle.faded(fill, isHighlighted ? 0.8 : isEnabled ? 1 : 0.45).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        }
        let color: NSColor = hasDestructiveAction ? HostStyle.Chrome.refusedText : isPrimary ? .white : contentTintColor ?? .labelColor
        let textColor = HostStyle.faded(color, isEnabled ? 1 : 0.45)
        let text = NSAttributedString(string: title, attributes: [
            .font: font ?? HostStyle.Font.body, .foregroundColor: textColor
        ])
        let size = text.size()
        let imageWidth = image?.size.width ?? 0
        var x = (bounds.width - size.width - imageWidth) / 2
        if let image {
            let rect = NSRect(x: x, y: (bounds.height - image.size.height) / 2,
                              width: imageWidth, height: image.size.height)
            if image.isTemplate {
                let tinted = NSImage(size: image.size, flipped: false) { frame in
                    image.draw(in: frame)
                    textColor.set()
                    frame.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: rect)
            } else {
                image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.45,
                           respectFlipped: true, hints: nil)
            }
            x += imageWidth
        }
        text.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2))
    }

    /// Matches the shortcut itself rather than through `keyEquivalent`: a
    /// Return key equivalent would draw the button as the window's default
    /// button, which SwiftUI's ⌘↩ shortcut does not.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !shortcut.isEmpty, isEnabled, !isHiddenOrHasHiddenAncestor, modifiers == shortcutModifiers,
              event.charactersIgnoringModifiers?.lowercased() == shortcut.lowercased() else { return false }
        performClick(nil)
        return true
    }

    override func accessibilityRole() -> NSAccessibility.Role? { accessibleRole }
    override func accessibilityLabel() -> String? { accessibleName }
    override func accessibilityTitle() -> String? { "" }
    override func accessibilityHelp() -> String? { accessibleHelp }
    override func accessibilityFrame() -> NSRect { ClipboardHistoryControls.accessibilityFrame(of: self) }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .description: return accessibilityLabel()
        case .title, .value: return ""
        case .help: return accessibilityHelp()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        performClick(nil)
        return true
    }

    @objc private func press() {
        guard isEnabled else { return }
        onPress()
    }
}
