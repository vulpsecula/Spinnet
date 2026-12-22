import AppKit
import CoreImage

/// About on the Settings stage.
final class AboutSettingsPageView: HostView {
    init(metadata: ApplicationMetadata, activation: ActivationModel, releases: SpinnetReleaseChecksModel,
         openURL: @escaping (URL) -> Bool) {
        super.init()
        let column = GeneralSettingsStack(spacing: HostStyle.Settings.Space.s5)
        column.addRow(AboutIdentityView(metadata: metadata), after: HostStyle.Settings.Space.s6)
        column.addRow(Self.section(localized("Activation"),
                                   card: ActivationSectionView(activation: activation, openURL: openURL)))

        let updates = SettingsCardView()
        let updateRows = GeneralSettingsStack(horizontalInset: HostStyle.Settings.Space.s4)
        updateRows.addRow(SpinnetReleaseChecksSectionView(releases: releases))
        updates.contentView.pinGeneralContent(updateRows)
        column.addRow(Self.section(localized("Spinnet updates"), card: updates))

        let credits = SettingsCardView()
        credits.contentView.pinGeneralContent(AboutCreditsView(metadata: metadata))
        let source = AboutSourceButton { _ = openURL(metadata.sourceURL) }
        column.addRow(Self.section(localized("Licence and credits"), card: credits, action: source))
        pinGeneralContent(SettingsPageScrollView(page: .about, column: column, width: HostStyle.Settings.columnWidth,
                                                 top: HostStyle.Settings.Space.s5, bottom: HostStyle.Settings.Space.s8))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private static func section(_ title: String, card: NSView, action: NSView? = nil) -> NSView {
        let section = GeneralSettingsStack(spacing: HostStyle.Settings.sectionHeadingGap)
        section.addRow(PrivacySectionHeading(title, trailing: action))
        section.addRow(card)
        return section
    }
}

private final class AboutIdentityView: HostView {
    private let icon: AboutApplicationIcon
    private let name: HostLabel
    private let version: HostLabel
    private let descriptionLabel: HostLabel
    private let iconSide: CGFloat = 68
    private let gap: CGFloat = 20

    init(metadata: ApplicationMetadata) {
        icon = AboutApplicationIcon(name: localized("\(metadata.name) application icon"))
        name = HostLabel(metadata.name, style: HostStyle.Settings.Font.titleSm, color: HostStyle.Chrome.strongLabel)
        version = HostLabel("\(metadata.versionAndBuild) · \(metadata.copyright)",
                            style: HostStyle.Settings.Font.caption, color: HostStyle.Chrome.secondary)
        descriptionLabel = HostLabel(metadata.description, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        super.init()
        name.tracking = -0.48
        for view in [icon, name, descriptionLabel, version] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var textX: CGFloat { iconSide + gap }

    private var textWidth: CGFloat { max(1, (bounds.width > textX ? bounds.width : HostStyle.Settings.columnWidth) - textX) }

    private var textRows: [(HostLabel, CGFloat, CGFloat)] {
        [(name, 0, name.size(forWidth: textWidth).height),
         (descriptionLabel, 2, descriptionLabel.size(forWidth: textWidth).height),
         (version, 6, version.size(forWidth: textWidth).height)]
    }

    private var textHeight: CGFloat {
        textRows.reduce(0) { $0 + $1.1 + $1.2 }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: max(iconSide, textHeight))
    }

    override func applyModelState() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let height = max(iconSide, textHeight)
        icon.frame = NSRect(x: 0, y: pixelRounded((height - iconSide) / 2), width: iconSide, height: iconSide)
        var y = pixelRounded((height - textHeight) / 2)
        for (label, spacing, height) in textRows {
            y += spacing
            label.frame = NSRect(x: textX, y: y, width: textWidth, height: height)
            y += height
        }
    }
}

private final class AboutApplicationIcon: HostView {
    private let image = GeneralSettingsDecorationImage()
    private let glow = AboutIconGlowView()
    private let name: String
    private let glowSide: CGFloat = 124

    init(name: String) {
        self.name = name
        super.init()
        clipsToBounds = false
        image.image = NSApplication.shared.applicationIconImage
        image.imageScaling = .scaleProportionallyUpOrDown
        addSubview(glow)
        addSubview(image)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(name)
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    var glowFrame: NSRect {
        NSRect(x: bounds.midX - glowSide / 2, y: bounds.midY - glowSide / 2, width: glowSide, height: glowSide)
    }

    override func layout() {
        super.layout()
        glow.frame = glowFrame
        image.frame = bounds
    }

    override func accessibilityFrame() -> NSRect {
        window.map { $0.convertToScreen(convert(glowFrame, to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.image.rawValue
        case .description: return name
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}

private final class AboutIconGlowView: HostView {
    private static let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
        HostStyle.rgb(0x5A96F4, alpha: 0.55).cgColor,
        HostStyle.rgb(0x5A96F4, alpha: 0).cgColor
    ] as CFArray, locations: nil)

    override init() {
        super.init()
        layerUsesCoreImageFilters = true
        if let blur = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: 8]) { // Not localized: a filter name
            layer?.filters = [blur]
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func draw(_ dirtyRect: NSRect) {
        guard let gradient = Self.gradient, let context = NSGraphicsContext.current?.cgContext else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: 43,
                                   options: [])
    }
}

private final class AboutSourceButton: NSButton, HostEnvironmentReading {
    private let label = HostLabel(localized("Source on GitHub"), style: HostStyle.Settings.Font.bodyStrong,
                                  color: HostStyle.Chrome.label)
    private let github = HostIconView(.githubLogo, size: 14, color: HostStyle.Chrome.label)
    private let chrome = SettingsCapsuleLayer()
    private let onPress: () -> Void
    private let padding = HostStyle.Settings.Space.s3
    private let gap = HostStyle.Settings.glyphGap
    private let height = HostStyle.Settings.Control.sm

    init(action: @escaping () -> Void) {
        onPress = action
        super.init(frame: .zero)
        wantsLayer = true
        chrome.shapeRadius = HostStyle.Settings.Radius.sm
        layer?.addSublayer(chrome)
        installSettingsCell(title: label.text, action: #selector(press)) { [weak self] in self?.refreshChrome() }
        setAccessibilityLabel(label.text)
        setAccessibilityTitle("")
        cell?.setAccessibilityTitle("")
        setAccessibilityHelp(localized("Open Spinnet's source repository in the default browser."))
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        for view in [github, label] { addSubview(view) }
        refreshChrome()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 2 * padding + gap + github.size + label.size(forWidth: .infinity).width,
               height: height)
    }

    func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshChrome()
    }

    override func layout() {
        super.layout()
        withoutLayerActions { chrome.resize(to: bounds) }
        var x = padding
        let labelSize = label.size(forWidth: .infinity)
        for (view, size) in [(github as NSView, github.intrinsicContentSize), (label, labelSize)] {
            view.frame = NSRect(x: x, y: pixelRounded((bounds.height - size.height) / 2), width: size.width, height: size.height)
            x += size.width + gap
        }
    }

    private func refreshChrome() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                let colors = HostStyle.Settings.buttonGlass
                chrome.setFill(colors.0, colors.1)
                chrome.setBorder(HostStyle.Settings.cardLine, width: HostStyle.Settings.hairline)
                chrome.setShadow(HostStyle.faded(HostStyle.Chrome.shadow, 0.08), radius: 2, down: 1)
                chrome.opacity = isHighlighted ? 0.78 : 1
            }
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        NSBezierPath(roundedRect: bounds, xRadius: HostStyle.Settings.Radius.sm, yRadius: HostStyle.Settings.Radius.sm)
            .contains(convert(point, from: superview)) && super.hitTest(point) != nil ? self : nil
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: HostStyle.Settings.Radius.sm, yRadius: HostStyle.Settings.Radius.sm).fill()
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityValue() -> Any? { nil }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.button.rawValue
        case .children: return []
        case .title, .value: return nil
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    @objc private func press() { onPress() }
}

private final class AboutCreditsView: HostView {
    private let rows: [(title: HostLabel, value: HostLabel)]
    private let divider = SettingsRowDividerView()

    init(metadata: ApplicationMetadata) {
        rows = [(localized("Licence"), metadata.licence),
                (localized("Acknowledgements"), metadata.acknowledgements)].map { title, value in
            let label = HostLabel(value, style: HostStyle.Settings.Font.bodyRegular, color: HostStyle.Chrome.secondary)
            label.alignment = .right
            return (HostLabel(title, style: HostStyle.Settings.Font.body), label)
        }
        super.init()
        for row in rows { addSubview(row.title); addSubview(row.value) }
        addSubview(divider)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: arrangeRows(width: bounds.width, place: false))
    }

    override func applyModelState() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        _ = arrangeRows(width: bounds.width, place: true)
    }

    private func arrangeRows(width: CGFloat, place: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let rowWidth = max(1, (width > 0 ? width : HostStyle.Settings.columnWidth) - 2 * inset)
        let gap = HostStyle.Settings.Space.s3
        var y: CGFloat = 0
        for (index, row) in rows.enumerated() {
            let valueWidth = min(row.value.intrinsicContentSize.width, rowWidth * 0.6)
            let titleWidth = max(1, rowWidth - valueWidth - gap)
            let titleHeight = row.title.size(forWidth: titleWidth).height
            let valueHeight = row.value.size(forWidth: valueWidth).height
            let height = max(HostStyle.Settings.Control.lg, max(titleHeight, valueHeight) + 2 * HostStyle.Settings.Space.s2)
            if place {
                row.title.frame = NSRect(x: inset, y: y + (height - titleHeight) / 2, width: titleWidth, height: titleHeight)
                row.value.frame = NSRect(x: inset + titleWidth + gap, y: y + (height - valueHeight) / 2,
                                         width: valueWidth, height: valueHeight)
            }
            y += height
            if index == 0 {
                let ruleInset = HostStyle.Settings.Space.s2_5
                if place {
                    divider.frame = NSRect(x: ruleInset, y: y, width: max(0, width - 2 * ruleInset),
                                           height: HostStyle.Settings.hairline)
                }
                y += HostStyle.Settings.hairline
            }
        }
        return y
    }
}

/// A standalone divider occupies one backing pixel. This lets the rows on
/// either side use the same snapped edge when their heights are integral.
final class AboutSettingsHairline: HostView {
    private let divider = SettingsRowDividerView()

    override init() {
        super.init()
        addSubview(divider)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: pixelRounded(divider.intrinsicContentSize.height))
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        let extra = HostStyle.Settings.Space.s4 - HostStyle.Settings.Space.s2_5
        divider.frame = bounds.insetBy(dx: -extra, dy: 0)
    }
}

/// SwiftUI snaps the pill's label and outline independently. In About's
/// rows the title rounds one pixel above the locally centred AppKit title
/// at 1x when the row starts below a half-point divider.
@MainActor
func placeAboutPill(_ button: PanelPillButton, at origin: NSPoint, titleRoundsUp: Bool) {
    button.frame = NSRect(origin: origin, size: button.intrinsicContentSize)
    guard titleRoundsUp, button.pixelScale == 1,
          let content = button.subviews.first as? SettingsPillContent else { return }
    button.layoutSubtreeIfNeeded()
    placeSettingsLabel(content.label, inside: content.bounds.offsetBy(dx: 0, dy: 1))
}
