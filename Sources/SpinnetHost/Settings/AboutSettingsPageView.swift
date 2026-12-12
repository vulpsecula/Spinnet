import AppKit
import CoreImage

/// About on the Settings stage.
final class AboutSettingsPageView: HostView {
    init(metadata: ApplicationMetadata, activation: ActivationModel, releases: SpinnetReleaseChecksModel,
         openURL: @escaping (URL) -> Bool) {
        super.init()
        let column = GeneralSettingsStack(spacing: HostStyle.Settings.Space.s6)
        let identity = SettingsCardView()
        identity.contentView.pinGeneralContent(AboutIdentityView(metadata: metadata, openURL: openURL))
        column.addRow(identity)

        let updates = SettingsCardView()
        let updateRows = GeneralSettingsStack(horizontalInset: HostStyle.Settings.Space.s4)
        updateRows.addRow(SpinnetReleaseChecksSectionView(releases: releases))
        updates.contentView.pinGeneralContent(updateRows)
        column.addRow(Self.section(localized("Spinnet updates"), card: updates))
        column.addRow(Self.section(localized("Activation"),
                                   card: ActivationSectionView(activation: activation, openURL: openURL)))

        let credits = SettingsCardView()
        credits.contentView.pinGeneralContent(AboutCreditsView(metadata: metadata))
        column.addRow(Self.section(localized("Licence and credits"), card: credits))
        pinGeneralContent(SettingsPageScrollView(page: .about, column: column, width: HostStyle.Settings.columnWidth,
                                                 top: HostStyle.Settings.Space.s5, bottom: HostStyle.Settings.Space.s8))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private static func section(_ title: String, card: NSView) -> NSView {
        let section = GeneralSettingsStack(spacing: HostStyle.Settings.Space.s2)
        let heading = SettingsSectionLabelView(title: title)
        if HostLocalization.locale.language.languageCode == .chinese {
            section.addRow(AboutLocalizedSectionHeading(heading))
        } else {
            section.addRow(heading)
        }
        section.addRow(card)
        return section
    }
}

/// On the Chinese page VoiceOver reads the catalog title, preserving the
/// case of the Spinnet name while the Settings label draws it in capitals.
private final class AboutLocalizedSectionHeading: HostView {
    private let heading: SettingsSectionLabelView

    init(_ heading: SettingsSectionLabelView) {
        self.heading = heading
        super.init()
        pinGeneralContent(heading)
        setAccessibilityElement(true)
        setAccessibilityRole(NSAccessibility.Role(rawValue: "AXHeading")) // Not localized: an accessibility role
        setAccessibilityLabel(heading.title)
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityFrame() -> NSRect {
        heading.subviews.first { $0 is HostLabel }?.accessibilityFrame() ?? settingsAccessibilityFrame
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return [] }
        return super.accessibilityAttributeValue(attribute)
    }
}

private final class AboutIdentityView: HostView {
    private let icon: AboutApplicationIcon
    private let name: HostLabel
    private let version: HostLabel
    private let descriptionLabel: HostLabel
    private let source: AboutSourceButton
    private let inset: CGFloat = HostStyle.Settings.Space.s5
    private let iconSide: CGFloat = 68
    private let gap: CGFloat = 20

    init(metadata: ApplicationMetadata, openURL: @escaping (URL) -> Bool) {
        icon = AboutApplicationIcon(name: localized("\(metadata.name) application icon"))
        name = HostLabel(metadata.name, style: HostStyle.Settings.Font.titleSm, color: HostStyle.Chrome.strongLabel)
        version = HostLabel(metadata.versionAndBuild, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        descriptionLabel = HostLabel(metadata.description, style: HostTextStyle(size: 13), color: HostStyle.Chrome.label)
        source = AboutSourceButton { _ = openURL(metadata.sourceURL) }
        super.init()
        name.tracking = -0.48
        for view in [icon, name, version, descriptionLabel, source] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var textX: CGFloat { inset + iconSide + gap }

    private var textWidth: CGFloat { max(1, (bounds.width > textX + inset ? bounds.width : HostStyle.Settings.columnWidth) - textX - inset) }

    private var textRows: [(HostLabel, CGFloat, CGFloat)] {
        [(name, 0, name.size(forWidth: textWidth).height),
         (version, 2, version.size(forWidth: textWidth).height),
         (descriptionLabel, 6, descriptionLabel.size(forWidth: textWidth).height)]
    }

    private var textHeight: CGFloat {
        textRows.reduce(0) { $0 + $1.1 + $1.2 } + 10 + source.intrinsicContentSize.height
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 2 * inset + max(iconSide, textHeight))
    }

    override func applyModelState() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func accessibilityChildren() -> [Any]? {
        // SwiftUI reads the topmost element first. The icon's glow starts
        // above the name at 100%, but below it at 150%.
        let iconTop = icon.frame.minY + icon.glowFrame.minY
        let first = iconTop <= name.frame.minY ? [icon as NSView, name] : [name as NSView, icon]
        return first + [version, descriptionLabel, source]
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return accessibilityChildren() }
        return super.accessibilityAttributeValue(attribute)
    }

    override func layout() {
        super.layout()
        let height = max(iconSide, textHeight)
        icon.frame = NSRect(x: inset, y: inset + pixelRounded((height - iconSide) / 2), width: iconSide, height: iconSide)
        var y = inset + pixelRounded((height - textHeight) / 2)
        for (label, spacing, height) in textRows {
            y += spacing
            label.frame = NSRect(x: textX, y: y, width: textWidth, height: height)
            y += height
        }
        source.frame = NSRect(origin: NSPoint(x: textX, y: y + 10), size: source.intrinsicContentSize)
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
    private let label = HostLabel(localized("Source on GitHub"), style: HostTextStyle(size: 12.5, weight: .semibold),
                                  color: HostStyle.Chrome.label)
    private let github = HostIconView(.githubLogo, size: 15, color: HostStyle.Chrome.label)
    private let external = HostIconView(.arrowSquareOut, size: 12, color: HostStyle.Chrome.secondary)
    private let onPress: () -> Void
    private let padding: CGFloat = 13
    private let gap: CGFloat = 7
    private let height: CGFloat = 28

    init(action: @escaping () -> Void) {
        onPress = action
        super.init(frame: .zero)
        installSettingsCell(title: label.text, action: #selector(press))
        setAccessibilityLabel(label.text)
        setAccessibilityTitle("")
        cell?.setAccessibilityTitle("")
        setAccessibilityHelp(localized("Open Spinnet's source repository in the default browser."))
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        for view in [github, label, external] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 2 * padding + 2 * gap + github.size + label.size(forWidth: .infinity).width + external.size,
               height: height)
    }

    func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        var x = padding
        let labelSize = label.size(forWidth: .infinity)
        for (view, size) in [(github as NSView, github.intrinsicContentSize), (label, labelSize),
                             (external, external.intrinsicContentSize)] {
            view.frame = NSRect(x: x, y: pixelRounded((bounds.height - size.height) / 2), width: size.width, height: size.height)
            x += size.width + gap
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        HostStyle.Chrome.well(0.08).setFill()
        settingsCapsule(bounds).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        settingsCapsule(bounds).contains(convert(point, from: superview)) && super.hitTest(point) != nil ? self : nil
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { settingsCapsule(bounds).fill() }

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
    private let dividers = [SettingsRowDividerView(), SettingsRowDividerView()]
    private let horizontalInset: CGFloat = HostStyle.Settings.Space.s4
    private let verticalInset: CGFloat = 2
    private let rowInset: CGFloat = 11
    private let titleWidth: CGFloat = 140
    private let gap: CGFloat = 16

    init(metadata: ApplicationMetadata) {
        rows = [(localized("Licence"), metadata.licence),
                (localized("Acknowledgements"), metadata.acknowledgements),
                (localized("Copyright"), metadata.copyright)].map { title, value in
            (HostLabel(title, style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.label),
             HostLabel(value, style: HostTextStyle(size: 13), color: HostStyle.Chrome.secondary))
        }
        super.init()
        for row in rows { addSubview(row.title); addSubview(row.value) }
        for divider in dividers { addSubview(divider) }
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
        let rowWidth = (width > 0 ? width : HostStyle.Settings.columnWidth) - 2 * horizontalInset
        let valueWidth = max(1, rowWidth - titleWidth - gap)
        var y = verticalInset
        for (index, row) in rows.enumerated() {
            let titleSize = row.title.size(forWidth: titleWidth)
            let valueSize = row.value.size(forWidth: valueWidth)
            let titleBaseline = row.title.firstBaseline(forWidth: titleWidth)
            let valueBaseline = row.value.firstBaseline(forWidth: valueWidth)
            let baseline = max(titleBaseline, valueBaseline)
            y += rowInset
            let titleY = y + baseline - titleBaseline
            let valueY = y + baseline - valueBaseline
            if place {
                row.title.frame = NSRect(x: horizontalInset, y: pixelRounded(titleY, .down), width: titleWidth, height: titleSize.height)
                row.value.frame = NSRect(x: horizontalInset + titleWidth + gap, y: pixelRounded(valueY, .down),
                                        width: valueWidth, height: valueSize.height)
            }
            y = max(titleY + titleSize.height, valueY + valueSize.height) + rowInset
            if index < dividers.count {
                let divider = dividers[index]
                let next = y + divider.intrinsicContentSize.height
                if place {
                    let top = pixelRounded(y, .down)
                    divider.frame = NSRect(x: horizontalInset, y: top, width: rowWidth, height: pixelRounded(next, .down) - top)
                }
                y = next
            }
        }
        return y + verticalInset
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
        divider.frame = bounds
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
