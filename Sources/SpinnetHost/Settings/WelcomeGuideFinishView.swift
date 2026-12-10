import AppKit

/// The Welcome Guide's You're Ready step: Starter Menu vs Empty Menu choice
/// (or the closing paragraph when no Starter Menu is offered), plus the
/// installs-under-way note while installs are running.
final class WelcomeGuideFinishView: HostView {
    private let guide: WelcomeGuideModel
    private let officialPlugins: OfficialPluginInstallModel
    private let offersStarterMenu: () -> Bool

    private let question = HostLabel(
        localized("How should your Menu start? You can change everything later in the Menu Editor."),
        color: .secondaryLabelColor
    )
    private let starterOption: WelcomeGuideMenuStartOptionButton
    private let emptyOption: WelcomeGuideMenuStartOptionButton
    private let fallbackNote = WelcomeGuideBalancedBodyLabel(
        localized("Next, add Menu Items to your Slots in the Menu Editor. Plugins from the Library provide them.")
    )
    private let installsNote = PluginSheetSymbolLabel(
        WelcomeGuideStep.installsUnderWayNote, symbol: "hourglass", color: .secondaryLabelColor
    )

    init(guide: WelcomeGuideModel, officialPlugins: OfficialPluginInstallModel,
         offersStarterMenu: @escaping () -> Bool) {
        self.guide = guide
        self.officialPlugins = officialPlugins
        self.offersStarterMenu = offersStarterMenu
        starterOption = WelcomeGuideMenuStartOptionButton(
            title: localized("Starter Menu"), symbol: "circle.grid.cross"
        ) { guide.menuStart = .starterMenu }
        emptyOption = WelcomeGuideMenuStartOptionButton(
            title: localized("Empty Menu"), symbol: "circle.dashed"
        ) { guide.menuStart = .empty }
        super.init()
        setAccessibilityElement(false)
        for child: NSView in [question, starterOption, emptyOption, fallbackNote, installsNote] {
            addSubview(child)
        }
        updateChoices()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateChoices() {
        let showsStarter = offersStarterMenu()
        let showsInstalls = !guide.canComplete
        let visibilityChanged = question.isHidden == showsStarter || installsNote.isHidden == showsInstalls
        question.isHidden = !showsStarter
        starterOption.isHidden = !showsStarter
        emptyOption.isHidden = !showsStarter
        fallbackNote.isHidden = showsStarter
        installsNote.isHidden = !showsInstalls
        if visibilityChanged { needsLayout = true }
        guard showsStarter else { return }
        let starterChanged = starterOption.update(selected: guide.menuStart == .starterMenu,
                                                  summary: WelcomeGuideStep.starterMenuSummary(officialPlugins.starterMenuNames))
        let emptyChanged = emptyOption.update(selected: guide.menuStart == .empty,
                                              summary: WelcomeGuideStep.emptyMenuSummary)
        if starterChanged || emptyChanged { needsLayout = true }
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = max(1, bounds.width)
        var y: CGFloat = 0
        if !question.isHidden {
            let qSize = question.size(forWidth: width)
            question.frame = NSRect(x: 0, y: y, width: qSize.width, height: qSize.height)
            y += qSize.height + 12

            let starterSize = starterOption.size(forWidth: width)
            starterOption.frame = NSRect(x: 0, y: y, width: width, height: starterSize.height)
            y += starterSize.height + 12

            let emptySize = emptyOption.size(forWidth: width)
            emptyOption.frame = NSRect(x: 0, y: y, width: width, height: emptySize.height)
            y += emptySize.height
        } else {
            let noteSize = fallbackNote.size(forWidth: width)
            fallbackNote.frame = NSRect(x: 0, y: y, width: noteSize.width, height: noteSize.height)
            y += noteSize.height
        }
        if !installsNote.isHidden {
            y += 16
            let size = installsNote.size(forWidth: width)
            installsNote.frame = NSRect(x: 0, y: y, width: size.width, height: size.height)
        }
    }

    override func accessibilityChildren() -> [Any]? {
        var children: [NSView] = question.isHidden ? [fallbackNote] : [question, starterOption, emptyOption]
        if !installsNote.isHidden { children.append(installsNote) }
        return NSAccessibility.unignoredChildren(from: children)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return accessibilityChildren() }
        return super.accessibilityAttributeValue(attribute)
    }
}

final class WelcomeGuideMenuStartOptionButton: NSButton {
    private let optionTitle: String
    private let actionHandler: () -> Void
    private let border = CAShapeLayer()
    private let radioIcon = WelcomeGuideSymbolView()
    private let titleIcon = WelcomeGuideSymbolView()
    private let titleLabel: HostLabel
    private let summaryLabel = pluginSheetLabel("", .callout, color: .secondaryLabelColor)

    private var summary = ""
    private var isChosen = false

    private static let radioFont = NSFont.systemFont(ofSize: 15)
    /// The exact heights SwiftUI lays the title symbols out at in `.headline`
    /// (bold, 13 pt); their images are a whole point taller.
    /// `WelcomeGuideSheetBehaviorTests` checks these against SwiftUI.
    static let titleSymbolHeights: [String: CGFloat] = ["circle.grid.cross": 17.5, "circle.dashed": 15.5]

    init(title: String, symbol: String, action: @escaping () -> Void) {
        optionTitle = title
        actionHandler = action
        titleLabel = pluginSheetLabel(title, .headline)
        super.init(frame: .zero)
        installSettingsCell(title: title, action: #selector(choose))
        layer?.addSublayer(border)
        border.fillColor = nil
        titleIcon.configure(symbol: symbol, color: .labelColor, font: PluginSheetTypography.headline.font, weight: .bold)
        titleIcon.layoutHeight = Self.titleSymbolHeights[symbol]
        titleLabel.accessibilityKind = .hidden
        summaryLabel.accessibilityKind = .hidden
        for child: NSView in [radioIcon, titleIcon, titleLabel, summaryLabel] { addSubview(child) }
        setAccessibilityLabel(title)
        updateBorderColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(selected: Bool, summary: String) -> Bool {
        guard radioIcon.image == nil || isChosen != selected || self.summary != summary else { return false }
        isChosen = selected
        self.summary = summary
        radioIcon.configure(symbol: selected ? "largecircle.fill.circle" : "circle",
                            color: selected ? .controlAccentColor : .secondaryLabelColor,
                            font: Self.radioFont)
        summaryLabel.attributedText = NSAttributedString(string: summary, attributes: [.font: PluginSheetTypography.callout.font])
        setAccessibilityValue(summary)
        setAccessibilitySelected(selected)
        updateBorderColors()
        needsLayout = true
        return true
    }

    func size(forWidth width: CGFloat) -> NSSize {
        measure(width: width, place: false)
    }

    override func layout() {
        super.layout()
        _ = measure(width: bounds.width, place: true)
        let lineWidth: CGFloat = isChosen ? 2 : 1
        withoutLayerActions {
            border.frame = bounds
            border.lineWidth = lineWidth
            let inset = bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            let radius = max(0, 10 - lineWidth / 2)
            border.path = CGPath(roundedRect: inset, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorderColors()
    }

    private func updateBorderColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                let stroke = isChosen ? NSColor.controlAccentColor : HostStyle.faded(.secondaryLabelColor, 0.25)
                border.strokeColor = stroke.cgColor
            }
        }
    }

    private func measure(width: CGFloat, place: Bool) -> NSSize {
        let inset: CGFloat = 14
        let radioSize = radioIcon.intrinsicContentSize
        let contentX = inset + radioSize.width + 12
        let textWidth = max(1, width - contentX - inset)

        let titleIconSize = titleIcon.intrinsicContentSize
        let titleTextX = contentX + titleIconSize.width + 8
        let titleSize = titleLabel.size(forWidth: max(1, width - titleTextX - inset))
        let titleRowHeight = max(titleIconSize.height, titleSize.height)

        let summarySize = summaryLabel.size(forWidth: textWidth)
        let vstackHeight = titleRowHeight + 3 + summarySize.height
        let height = inset + max(radioSize.height, vstackHeight) + inset

        if place {
            radioIcon.frame = NSRect(x: inset, y: inset, width: radioSize.width, height: radioSize.height)
            let iconY = inset + pixelRounded((titleRowHeight - titleIconSize.height) / 2, .toNearestOrEven)
            titleIcon.frame = NSRect(x: contentX, y: iconY, width: titleIconSize.width, height: titleIconSize.height)
            let titleY = inset + pixelRounded((titleRowHeight - titleSize.height) / 2, .toNearestOrEven)
            titleLabel.frame = NSRect(x: titleTextX, y: titleY, width: titleSize.width, height: titleSize.height)
            summaryLabel.frame = NSRect(x: contentX, y: inset + titleRowHeight + 3,
                                        width: summarySize.width, height: summarySize.height)
        }
        return NSSize(width: width, height: height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { optionTitle }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { summary }
    override func isAccessibilitySelected() -> Bool { isChosen }
    override func accessibilityChildren() -> [Any]? { [] }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.button.rawValue
        case .description: return optionTitle
        case .title: return nil
        case .value: return summary
        case .selected: return NSNumber(value: isChosen)
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    @objc private func choose() { actionHandler() }
}

/// Body text following `hostEnvironment.textScale` with SwiftUI's orphan-word
/// balancing on the last line.
private final class WelcomeGuideBalancedBodyLabel: HostView {
    private let text: String
    private let label: HostLabel
    private let ruler = HostLabel()
    private var measured: (width: CGFloat, scale: CGFloat, size: NSSize)?

    init(_ text: String, color: NSColor = .labelColor) {
        self.text = text
        label = HostLabel(text, color: color)
        super.init()
        setAccessibilityElement(false)
        ruler.isHidden = true
        ruler.accessibilityKind = .hidden
        addSubview(ruler)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func size(forWidth width: CGFloat) -> NSSize {
        let scale = hostEnvironment.textScale
        if let measured, measured.width == width, measured.scale == scale { return measured.size }
        let size = label.size(forWidth: width)
        let words = text.split(whereSeparator: \.isWhitespace)
        guard width.isFinite, words.count >= 3, let last = words.last else { return size }
        let prefix = text[..<last.startIndex].trimmingCharacters(in: .whitespaces)
        guard !prefix.hasSuffix("\n") else { return size }
        ruler.text = prefix
        guard ruler.size(forWidth: width).height < size.height else { return size }
        let earlier = text[..<words[words.count - 2].startIndex].trimmingCharacters(in: .whitespaces)
        ruler.text = earlier
        let prefixWidth = ruler.size(forWidth: width).width
        let font = HostStyle.TextStyle.body.nsFont(scale: scale)
        let shortened = prefixWidth + pixelRounded(font.pointSize * 0.27, .up)
        let balanced = label.size(forWidth: min(width, shortened))
        let accepted = balanced.height == size.height ? balanced : size
        measured = (width, scale, accepted)
        return accepted
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        measured = nil
        needsLayout = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        measured = nil
        needsLayout = true
    }

    override func layout() {
        super.layout()
        label.frame = bounds
    }
}
