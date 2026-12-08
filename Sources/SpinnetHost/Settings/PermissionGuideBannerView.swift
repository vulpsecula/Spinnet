import AppKit
import QuartzCore

/// The prompt above the Settings stage while the permission guide is open.
final class PermissionGuideBannerView: HostView {
    private static let width: CGFloat = 310
    private static let padding: CGFloat = 14
    private static let spacing: CGFloat = 8

    private static let foreground = HostStyle.dynamic(light: 0x484848, dark: 0xE7E7E7)
    private let spokenHeading = NSAccessibilityElement()
    private let heading = HostLabel(localized("Spinnet Permissions"))
    private let detail = HostLabel(localized("Accessibility is recommended for mouse triggers, selected text, Paste, and Cut. You can skip and use permission-free Commands. Input Monitoring is not requested. Screen Recording and app-specific Automation are deferred until an explicit feature action."))
    private let icon = PermissionGuideSymbol()
    private let open = PermissionGuideButton()
    private let skip = PermissionGuideButton()
    private let material = NSVisualEffectView()
    private let border = CAShapeLayer()
    private let openSettings: () -> Void
    private let dismiss: () -> Void

    init(openSettings: @escaping () -> Void, dismiss: @escaping () -> Void) {
        self.openSettings = openSettings
        self.dismiss = dismiss
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Spinnet Permissions"))
        setAccessibilityChildren([spokenHeading, detail, open, skip])
        spokenHeading.setAccessibilityRole(.staticText)
        spokenHeading.setAccessibilityValue(heading.text)
        spokenHeading.setAccessibilityParent(self)
        heading.accessibilityKind = .hidden

        material.material = .popover
        material.blendingMode = .withinWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 12
        material.layer?.cornerCurve = .continuous
        material.layer?.masksToBounds = true
        material.setAccessibilityElement(false)
        addSubview(material)
        layer?.addSublayer(border)
        border.fillColor = nil
        border.lineWidth = 1

        // SwiftUI's .headline, at any Text Size: 13-point bold without the
        // leading that NSFont.preferredFont(forTextStyle: .headline) carries.
        let headline = NSFont.systemFont(ofSize: 13, weight: .bold)
        let caption = NSFont.systemFont(ofSize: 10)
        heading.attributedText = NSAttributedString(string: heading.text, attributes: [.font: headline])
        detail.attributedText = NSAttributedString(string: detail.text, attributes: [.font: caption])
        heading.textColor = Self.foreground
        detail.textColor = Self.foreground
        icon.image = NSImage(systemSymbolName: "hand.raised", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: headline.pointSize, weight: .bold))
        icon.contentTintColor = Self.foreground
        icon.setAccessibilityElement(false)
        addSubview(icon)
        addSubview(heading)
        addSubview(detail)
        configure(open, title: localized("Open Accessibility Settings"), action: #selector(openAccessibility))
        configure(skip, title: localized("Skip for now"), action: #selector(skipGuide))
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let height = 2 * Self.padding + 2 * Self.spacing + headingHeight + detailSize.height + buttonsHeight
        return NSSize(width: Self.width, height: height)
    }

    override func layout() {
        super.layout()
        material.frame = bounds
        withoutLayerActions {
            border.frame = bounds
            border.path = StageGlassView.outline(in: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 11.5)
            layer?.shadowPath = StageGlassView.outline(in: bounds, radius: 12)
        }

        let padding = Self.padding
        let symbol = icon.image?.size ?? .zero
        icon.frame = NSRect(x: padding, y: padding + pixelRounded((headingHeight - symbol.height) / 2),
                            width: ceil(symbol.width), height: ceil(symbol.height))
        let titleSize = heading.intrinsicContentSize
        // The Label centres its title on the taller symbol: half a point
        // lower at 2x, while at 1x SwiftUI rounds that half point away.
        let headingY = pixelRounded(padding + (headingHeight - titleSize.height) / 2, .toNearestOrEven)
        heading.frame = NSRect(x: icon.frame.maxX + 8, y: headingY, width: titleSize.width, height: titleSize.height)
        let headingFrame = NSRect(x: padding + 3, y: padding, width: heading.frame.maxX - padding - 3, height: 16)
        if let window { spokenHeading.setAccessibilityFrame(window.convertToScreen(convert(headingFrame, to: nil))) }
        let detailY = padding + headingHeight + Self.spacing
        detail.frame = NSRect(x: padding, y: detailY, width: Self.width - 2 * padding, height: detailSize.height)

        let buttonsY = detail.frame.maxY + Self.spacing
        open.frame = NSRect(origin: NSPoint(x: padding, y: buttonsY), size: NSSize(width: open.intrinsicContentSize.width, height: buttonsHeight))
        skip.frame = NSRect(origin: NSPoint(x: open.frame.maxX + Self.spacing, y: buttonsY),
                            size: NSSize(width: skip.intrinsicContentSize.width, height: buttonsHeight))
    }

    override func updateLayerColors() {
        withoutLayerActions {
            border.strokeColor = NSColor.separatorColor.cgColor
            open.updateColors(foreground: Self.foreground)
            skip.updateColors(foreground: Self.foreground)
            layer?.shadowColor = NSColor.black.cgColor
            layer?.shadowOpacity = 0.14
            layer?.shadowRadius = 12
            layer?.shadowOffset = NSSize(width: 0, height: -4)
        }
    }

    private var headingHeight: CGFloat { max(17, ceil(icon.image?.size.height ?? 0)) }
    private var detailSize: NSSize { detail.size(forWidth: Self.width - 2 * Self.padding) }
    private var buttonsHeight: CGFloat { 20 }

    private func configure(_ button: NSButton, title: String, action: Selector) {
        button.title = title
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
        button.target = self
        button.action = action
        button.setAccessibilityLabel(title)
        addSubview(button)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role { return NSAccessibility.Role.group.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }

    @objc private func openAccessibility() { openSettings() }
    @objc private func skipGuide() { dismiss() }
}

private final class PermissionGuideSymbol: NSImageView {
    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? { nil }
    override func accessibilityRole() -> NSAccessibility.Role? { nil }
    override func accessibilityLabel() -> String? { nil }
    override func accessibilityTitle() -> String? { nil }
}

private final class PermissionGuideButton: NSButton {
    private var foreground = NSColor.labelColor

    func updateColors(foreground: NSColor) {
        self.foreground = foreground
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let fill = HostStyle.dynamic(light: 0xE8E8E8, dark: 0x1B1B1B)
        (isHighlighted ? HostStyle.faded(foreground, 0.16) : fill).setFill()
        let rect = bounds.insetBy(dx: 0, dy: 0.5)
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        let text = NSAttributedString(string: title, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .small)),
            .foregroundColor: foreground
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: pixelRounded(bounds.midX - size.width / 2),
                             y: pixelRounded(bounds.midY - size.height / 2)))
    }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { nil }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.button.rawValue
        case .title, .value: return nil
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
