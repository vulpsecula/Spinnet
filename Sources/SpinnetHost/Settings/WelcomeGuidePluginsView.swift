import AppKit
import SpinnetCore

/// The Welcome Guide's Install Plugins step: explanation, scrolling card of
/// Official Plugins, and the revoke-access note.
final class WelcomeGuidePluginsView: HostView {
    private let explanation = HostLabel(
        localized("Official Plugins are published in SpinnetPlugins. Choose the ones to install now; installed Plugins wait in the Library until you add them to Slots."),
        color: .secondaryLabelColor
    )
    private let card = SettingsCardView()
    private let scrollView = NSScrollView()
    private let document = HostView()
    private let rows: [WelcomeGuidePluginRowView]
    private let dividers: [WelcomeGuideDivider]
    private let shieldNote = WelcomeGuideCaptionSymbolLabel(
        localized("You can revoke access later in Plugin Settings."),
        symbol: "checkmark.shield", color: .secondaryLabelColor
    )

    init(officialPlugins: OfficialPluginInstallModel) {
        rows = officialPlugins.plugins.map { WelcomeGuidePluginRowView(plugin: $0, officialPlugins: officialPlugins) }
        dividers = Array(officialPlugins.plugins.dropFirst()).map { _ in WelcomeGuideDivider() }
        super.init()
        setAccessibilityElement(false)
        document.setAccessibilityElement(false)

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.documentView = document
        card.contentView.addSubview(scrollView)
        installScroller()

        for (index, row) in rows.enumerated() {
            document.addSubview(row)
            if index < dividers.count { document.addSubview(dividers[index]) }
        }
        addSubview(explanation)
        addSubview(card)
        addSubview(shieldNote)

        NotificationCenter.default.addObserver(self, selector: #selector(installScroller),
                                               name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        updatePlugins()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updatePlugins() {
        for row in rows {
            if row.update() { needsLayout = true }
        }
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = max(1, bounds.width)
        let explanationSize = explanation.size(forWidth: width)
        explanation.frame = NSRect(origin: .zero, size: explanationSize)

        let shieldSize = shieldNote.size(forWidth: width)
        let shieldY = pixelRounded(max(explanationSize.height + 24, bounds.height - shieldSize.height))
        shieldNote.frame = NSRect(x: 0, y: shieldY, width: shieldSize.width, height: shieldSize.height)

        let cardY = explanationSize.height + 12
        let cardHeight = max(0, shieldY - 12 - cardY)
        card.frame = NSRect(x: 0, y: cardY, width: width, height: cardHeight)
        let cardBounds = NSRect(origin: .zero, size: card.frame.size)
        scrollView.frame = cardBounds

        let contentWidth = max(1, cardBounds.width)
        let rowWidth = max(1, contentWidth - 28)
        var y: CGFloat = 0
        for (index, row) in rows.enumerated() {
            let rowHeight = row.size(forWidth: rowWidth).height
            let top = pixelRounded(y)
            let bottom = pixelRounded(y + rowHeight)
            row.frame = NSRect(x: 14, y: top, width: rowWidth, height: bottom - top)
            y += rowHeight
            if index < dividers.count {
                let dividerHeight = dividers[index].intrinsicContentSize.height
                let dividerTop = pixelRounded(y)
                dividers[index].frame = NSRect(x: 14, y: dividerTop, width: rowWidth, height: dividerHeight)
                y += dividerHeight
            }
        }
        document.frame = NSRect(x: 0, y: 0, width: contentWidth, height: pixelRounded(y))
    }

    @objc private func installScroller() {
        if !(scrollView.verticalScroller is HostScroller) { scrollView.verticalScroller = HostScroller() }
        if !scrollView.hasVerticalScroller { scrollView.hasVerticalScroller = true }
        if scrollView.hasHorizontalScroller { scrollView.hasHorizontalScroller = false }
        if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
        if !scrollView.autohidesScrollers { scrollView.autohidesScrollers = true }
    }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: [explanation, scrollView, shieldNote])
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return accessibilityChildren() }
        return super.accessibilityAttributeValue(attribute)
    }
}

final class WelcomeGuidePluginRowView: HostView {
    private let plugin: OfficialPlugin
    private let officialPlugins: OfficialPluginInstallModel

    private let checkBox: WelcomeGuidePluginCheckBox
    private let nameLabel: HostLabel
    private let summaryLabel: HostLabel
    private let spinner = WelcomeGuideSpinner()
    private let installedLabel = WelcomeGuideCaptionSymbolLabel(
        localized("Installed"), symbol: "checkmark.circle.fill", color: .systemGreen
    )
    private let errorLabel = pluginSheetLabel("", .caption, color: .systemOrange)
    private let retryButton: PluginSheetButton

    private var state: OfficialPluginInstallModel.State = .notInstalled
    private var hasState = false

    init(plugin: OfficialPlugin, officialPlugins: OfficialPluginInstallModel) {
        self.plugin = plugin
        self.officialPlugins = officialPlugins
        checkBox = WelcomeGuidePluginCheckBox(spokenName: plugin.name)
        nameLabel = pluginSheetLabel(plugin.name, .headline)
        summaryLabel = pluginSheetLabel(plugin.summary, .caption, color: .secondaryLabelColor)
        retryButton = PluginSheetButton(localized("Retry"), size: .small) {
            officialPlugins.retry(plugin.id)
        }
        super.init()
        setAccessibilityElement(false)

        checkBox.target = self
        checkBox.action = #selector(toggleSelection)
        nameLabel.accessibilityKind = .hidden
        summaryLabel.accessibilityKind = .hidden

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityLabel(localized("Installing \(plugin.name)"))

        retryButton.nameForAccessibility(localized("Retry \(plugin.name)"))

        for child: NSView in [checkBox, nameLabel, summaryLabel, spinner, installedLabel, errorLabel, retryButton] {
            addSubview(child)
        }
        update()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    @discardableResult
    func update() -> Bool {
        let nextState = officialPlugins.state(for: plugin.id)
        let selection: NSControl.StateValue = officialPlugins.isSelected(plugin.id) ? .on : .off
        if checkBox.state != selection { checkBox.state = selection }

        guard !hasState || state != nextState else { return false }
        hasState = true
        let enabled = nextState != .installed
        checkBox.isEnabled = enabled
        nameLabel.alphaValue = enabled ? 1 : 0.30
        summaryLabel.alphaValue = enabled ? 1 : 0.30

        state = nextState
        switch nextState {
        case .notInstalled:
            spinner.stopAnimation(nil)
            spinner.isHidden = true
            installedLabel.isHidden = true
            errorLabel.isHidden = true
            retryButton.isHidden = true
        case .downloading:
            spinner.isHidden = false
            spinner.startAnimation(nil)
            installedLabel.isHidden = true
            errorLabel.isHidden = true
            retryButton.isHidden = true
        case .installed:
            spinner.stopAnimation(nil)
            spinner.isHidden = true
            installedLabel.isHidden = false
            errorLabel.isHidden = true
            retryButton.isHidden = true
        case .failed(let message):
            spinner.stopAnimation(nil)
            spinner.isHidden = true
            installedLabel.isHidden = true
            errorLabel.isHidden = false
            errorLabel.attributedText = NSAttributedString(string: message, attributes: [.font: PluginSheetTypography.caption.font])
            retryButton.isHidden = false
        }
        needsLayout = true
        return true
    }

    func size(forWidth width: CGFloat) -> NSSize {
        measure(width: width, place: false)
    }

    override func layout() {
        super.layout()
        _ = measure(width: bounds.width, place: true)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if checkBox.isEnabled, nameLabel.frame.union(summaryLabel.frame).contains(point) { return }
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if checkBox.isEnabled, nameLabel.frame.union(summaryLabel.frame).contains(point) {
            checkBox.performClick(nil)
            return
        }
        super.mouseUp(with: event)
    }

    @objc private func toggleSelection() {
        officialPlugins.setSelected(checkBox.state == .on, for: plugin.id)
    }

    private func measure(width: CGFloat, place: Bool) -> NSSize {
        let boxSize = checkBox.intrinsicContentSize
        let boxGap: CGFloat = 5
        let labelX = boxSize.width + boxGap

        var trailingWidth: CGFloat = 0
        var trailingHeight: CGFloat = 0
        var errorSize: NSSize = .zero
        var retrySize: NSSize = .zero
        var installedSize: NSSize = .zero
        var spinnerSize: NSSize = .zero

        switch state {
        case .notInstalled:
            trailingWidth = 24
        case .downloading:
            spinnerSize = spinner.intrinsicContentSize
            trailingWidth = spinnerSize.width + 36
            trailingHeight = spinnerSize.height
        case .installed:
            installedSize = installedLabel.size(forWidth: width)
            trailingWidth = installedSize.width + 36
            trailingHeight = installedSize.height
        case .failed:
            retrySize = retryButton.intrinsicContentSize
            errorSize = errorLabel.size(forWidth: 220)
            trailingWidth = errorSize.width + 12 + retrySize.width + 36
            trailingHeight = max(errorSize.height, retrySize.height)
        }

        let textWidth = max(1, width - labelX - trailingWidth)
        let nameSize = nameLabel.size(forWidth: textWidth)
        let summarySize = summaryLabel.size(forWidth: textWidth)
        let textHeight = nameSize.height + 2 + summarySize.height

        // SwiftUI's checkbox Toggle aligns the box with the label's first
        // baseline (13 pt for .headline). On a 1x screen the box's baseline is
        // 13.08 pt, pushing the label down by 0.08 pt before pixel rounding,
        // and the rows' fractions add up down the list; on a 2x screen it is
        // 13 pt and the rows stay a whole row apart (measured against SwiftUI's
        // accessibility frames in WelcomeGuideSheetTwinTests).
        let boxBaselineFraction: CGFloat = pixelScale >= 2 ? 0 : 0.08
        let boxBaseline = boxSize.height - checkBox.baselineOffsetFromBottom + boxBaselineFraction
        let nameBaseline = nameLabel.firstBaseline(forWidth: textWidth)
        let baseline = max(boxBaseline, nameBaseline)
        let boxOffset = baseline - boxBaseline
        let textOffset = baseline - nameBaseline
        let toggleHeight = max(boxOffset + boxSize.height, textOffset + textHeight)
        let contentHeight = max(toggleHeight, trailingHeight)
        let totalHeight = contentHeight + 16

        if place {
            let toggleY = 8 + (contentHeight - toggleHeight) / 2
            checkBox.frame = NSRect(x: 0, y: pixelRounded(toggleY + boxOffset, .toNearestOrEven),
                                    width: boxSize.width, height: boxSize.height)

            let textY = pixelRounded(toggleY + textOffset, .toNearestOrEven)
            nameLabel.frame = NSRect(x: labelX, y: textY, width: nameSize.width, height: nameSize.height)
            summaryLabel.frame = NSRect(x: labelX, y: textY + nameSize.height + 2,
                                        width: summarySize.width, height: summarySize.height)
            let spokenWidth = labelX + max(nameSize.width, summarySize.width)
            checkBox.spokenRectInSuperview = NSRect(x: 0, y: toggleY, width: spokenWidth, height: toggleHeight)

            switch state {
            case .notInstalled:
                break
            case .downloading:
                let y = 8 + pixelRounded((contentHeight - spinnerSize.height) / 2, .toNearestOrEven)
                spinner.frame = NSRect(x: width - spinnerSize.width, y: y,
                                       width: spinnerSize.width, height: spinnerSize.height)
            case .installed:
                let y = 8 + pixelRounded((contentHeight - installedSize.height) / 2, .toNearestOrEven)
                installedLabel.frame = NSRect(x: width - installedSize.width, y: y,
                                              width: installedSize.width, height: installedSize.height)
            case .failed:
                let retryX = width - retrySize.width
                let retryY = 8 + pixelRounded((contentHeight - retrySize.height) / 2, .toNearestOrEven)
                retryButton.frame = NSRect(x: retryX, y: retryY, width: retrySize.width, height: retrySize.height)

                let errorX = retryX - 12 - errorSize.width
                let errorY = 8 + pixelRounded((contentHeight - errorSize.height) / 2)
                errorLabel.frame = NSRect(x: errorX, y: errorY, width: errorSize.width, height: errorSize.height)
            }
        }
        return NSSize(width: width, height: totalHeight)
    }

    override func accessibilityChildren() -> [Any]? {
        var children: [NSView] = [checkBox]
        switch state {
        case .notInstalled: break
        case .downloading: children.append(spinner)
        case .installed: children.append(installedLabel)
        case .failed: children.append(contentsOf: [errorLabel, retryButton])
        }
        return NSAccessibility.unignoredChildren(from: children)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return accessibilityChildren() }
        return super.accessibilityAttributeValue(attribute)
    }
}

private final class WelcomeGuidePluginCheckBox: NSButton {
    let spokenName: String
    var spokenRectInSuperview: NSRect = .zero

    init(spokenName: String) {
        self.spokenName = spokenName
        super.init(frame: .zero)
        setButtonType(.switch)
        title = ""
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(spokenName)
        cell?.setAccessibilityLabel(spokenName)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilityLabel() -> String? { spokenName }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { NSNumber(value: state == .on ? 1 : 0) }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityChildren() -> [Any]? { [] }

    override func accessibilityFrame() -> NSRect {
        guard let superview, !spokenRectInSuperview.isEmpty else { return settingsAccessibilityFrame }
        return window.map { $0.convertToScreen(superview.convert(spokenRectInSuperview, to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.checkBox.rawValue
        case .description: return spokenName
        case .title: return nil
        case .value: return NSNumber(value: state == .on ? 1 : 0)
        case .enabled: return NSNumber(value: isEnabled)
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}

private final class WelcomeGuideSpinner: NSProgressIndicator {
    override func accessibilityValue() -> NSNumber? { NSNumber(value: 0) }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .value { return NSNumber(value: 0) }
        return super.accessibilityAttributeValue(attribute)
    }
}

/// A `.caption`-styled SF Symbol + text label matching SwiftUI's `Label(_:systemImage:).font(.caption)`.
private final class WelcomeGuideCaptionSymbolLabel: HostView {
    private let icon = WelcomeGuideSymbolView()
    private let label: HostLabel
    private let symbol: String

    init(_ text: String, symbol: String, color: NSColor) {
        self.symbol = symbol
        label = pluginSheetLabel(text, .caption, color: color)
        super.init()
        icon.configure(symbol: symbol, color: color, font: PluginSheetTypography.caption.font)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(text)
        label.accessibilityKind = .hidden
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var textX: CGFloat { icon.intrinsicContentSize.width + 8 }

    func size(forWidth width: CGFloat) -> NSSize {
        let text = label.size(forWidth: max(1, width - textX))
        return NSSize(width: textX + text.width, height: max(icon.intrinsicContentSize.height, text.height))
    }

    override func layout() {
        super.layout()
        let symbolSize = icon.intrinsicContentSize
        let textSize = label.size(forWidth: max(1, bounds.width - textX))
        let shieldOffset: CGFloat = symbol == "checkmark.shield" ? pixelRounded(0.5) : 0
        let iconY = pixelRounded((textSize.height - symbolSize.height) / 2 + shieldOffset, .toNearestOrEven)
        icon.frame = NSRect(x: 0, y: iconY, width: symbolSize.width, height: symbolSize.height)
        label.frame = NSRect(x: textX, y: 0, width: textSize.width, height: textSize.height)
    }

    override func accessibilityFrame() -> NSRect {
        let start: CGFloat = 1
        let rect = NSRect(x: start, y: 0, width: max(0, bounds.width - start), height: bounds.height)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    override func accessibilityChildren() -> [Any]? { [] }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.staticText.rawValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
