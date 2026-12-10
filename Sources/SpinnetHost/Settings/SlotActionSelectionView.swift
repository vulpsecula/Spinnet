import AppKit
import SpinnetCore

final class SlotActionSelectionView: PluginSheetStack {
    private let draft: MenuItemConfigurationDraft
    private let plugin: PluginManifest
    private let primaryLabel = HostLabel(localized("Primary Action"))
    private let primaryPopUp: PluginSheetPopUp
    private let primaryRow: PluginSheetRow
    private let primaryExplanation = PluginSheetParagraph("", typography: .caption)
    private let primaryExplanationRow: PluginSheetRow
    private let alternateStack = PluginSheetStack(spacing: 8, fillsWidth: true)
    private let alternateHeading = pluginSheetLabel(localized("Alternate Actions"), .subheadlineEmphasis)
    private let alternateEmpty = pluginSheetLabel(localized("This Plugin does not provide another Action."),
                                                  .caption, color: .secondaryLabelColor)
    private var alternateRows: [CommandID: AlternateRow] = [:]

    init(draft: MenuItemConfigurationDraft, plugin: PluginManifest) {
        self.draft = draft
        self.plugin = plugin
        primaryPopUp = PluginSheetPopUp(titles: plugin.commands.map(\.title), label: primaryLabel)
        primaryRow = PluginSheetRow(
            [(primaryLabel, .fixed(118)), (PluginSheetStack([primaryPopUp], spacing: 0), .remaining)],
            spacing: 12, baselineAligned: true
        )
        primaryExplanationRow = PluginSheetRow([(PluginSheetRow.spacer(), .fixed(118)), (primaryExplanation, .remaining)],
                                               spacing: 12)
        let header = PluginSheetStack([
            pluginSheetLabel(localized("Choose Actions"), .headline),
            PluginSheetParagraph(
                localized("Choose the Action used by the normal gesture, then select which other Plugin Actions appear in the runtime right-click menu."),
                typography: .subheadline
            )
        ], spacing: 4, fillsWidth: true)
        super.init([header, primaryRow, primaryExplanationRow, alternateStack], spacing: 12, fillsWidth: true)
        primaryRow.setAccessibilityElement(true)
        primaryRow.setAccessibilityRole(.group)
        primaryRow.setAccessibilityLabel(localized("Primary Action"))
        primaryPopUp.onChange = { [weak self] index in
            guard let self, self.plugin.commands.indices.contains(index) else { return }
            self.draft.primaryCommandID = self.plugin.commands[index].id
        }
        updateMenuIcons()
        update()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateMenuIcons()
    }

    func update() {
        let selectedIndex = plugin.commands.firstIndex { $0.id == draft.primaryCommandID } ?? -1
        if primaryPopUp.indexOfSelectedItem != selectedIndex {
            primaryPopUp.selectItem(at: selectedIndex)
        }
        let explanation = draft.command(draft.primaryCommandID)?.explanation
        primaryExplanation.text = explanation ?? ""
        primaryExplanationRow.isHidden = explanation == nil

        let alternates = draft.alternateCommands
        if alternates.isEmpty {
            alternateStack.replaceItems([alternateHeading, alternateEmpty])
        } else {
            let rows: [NSView] = alternates.map { command in
                let row = alternateRows[command.id] ?? AlternateRow(command: command, draft: draft)
                alternateRows[command.id] = row
                row.update(draft: draft)
                return row
            }
            alternateStack.replaceItems([alternateHeading] + rows)
        }
        invalidateSheetLayout()
    }

    private func updateMenuIcons() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.isDark
            for (index, command) in plugin.commands.enumerated() {
                guard let item = primaryPopUp.item(at: index) else { continue }
                item.image = Self.menuImage(for: draft.icon(for: command.id), side: 16, dark: isDark)
            }
        }
    }

    private static func menuImage(for icon: MenuItemIcon, side: CGFloat, dark: Bool) -> NSImage? {
        if let picture = icon.picture,
           let source = NSImage(contentsOf: (dark ? picture.darkURL : nil) ?? picture.url),
           source.size.width > 0, source.size.height > 0 {
            let scale = side / max(source.size.width, source.size.height)
            source.size = NSSize(width: source.size.width * scale, height: source.size.height * scale)
            source.isTemplate = picture.isTemplate
            return source
        }
        return NSImage(systemSymbolName: icon.drawable.symbolName, accessibilityDescription: nil)
    }

    private final class AlternateRow: HostView, PluginSheetMeasuring {
        private let command: CommandDeclaration
        private let toggle: AlternateCheckBox
        private let up: PluginSheetButton
        private let down: PluginSheetButton
        private let buttonSpacing: CGFloat = 8
        private let minimumGap: CGFloat = 4

        init(command: CommandDeclaration, draft: MenuItemConfigurationDraft) {
            self.command = command
            toggle = AlternateCheckBox(command: command, icon: draft.icon(for: command.id)) { enabled in
                draft.setAlternate(command.id, enabled: enabled)
            }
            up = PluginSheetButton("", symbol: "chevron.up", borderless: true) {
                draft.moveAlternate(command.id, by: -1)
            }
            down = PluginSheetButton("", symbol: "chevron.down", borderless: true) {
                draft.moveAlternate(command.id, by: 1)
            }
            up.nameForAccessibility(localized("Move Alternate Action \(command.title) up"))
            down.nameForAccessibility(localized("Move Alternate Action \(command.title) down"))
            super.init()
            for child in [toggle, up, down] { addSubview(child) }
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func update(draft: MenuItemConfigurationDraft) {
            toggle.isOn = draft.isAlternateEnabled(command.id)
            up.isEnabled = draft.canMoveAlternate(command.id, by: -1)
            down.isEnabled = draft.canMoveAlternate(command.id, by: 1)
        }

        func size(forWidth width: CGFloat) -> NSSize { measure(width: width, place: false) }

        override var intrinsicContentSize: NSSize {
            size(forWidth: bounds.width > 0 ? bounds.width : .infinity)
        }

        override func layout() {
            super.layout()
            _ = measure(width: bounds.width, place: true)
        }

        private func measure(width: CGFloat, place: Bool) -> NSSize {
            let upSize = up.size(forWidth: width)
            let downSize = down.size(forWidth: width)
            let trailingWidth = upSize.width + buttonSpacing + downSize.width
            let available = width.isFinite ? max(1, width - trailingWidth - buttonSpacing - minimumGap) : width
            let toggleSize = toggle.size(forWidth: available)
            let height = max(toggleSize.height, upSize.height, downSize.height)
            let usedWidth = width.isFinite ? width : toggleSize.width + minimumGap + buttonSpacing + trailingWidth
            if place {
                let toggleY = pixelRounded((height - toggleSize.height) / 2, .toNearestOrEven)
                toggle.frame = NSRect(x: 0, y: toggleY, width: toggleSize.width, height: toggleSize.height)
                let downX = pixelRounded(usedWidth - downSize.width)
                let upX = pixelRounded(downX - buttonSpacing - upSize.width)
                up.frame = NSRect(x: upX, y: pixelRounded((height - upSize.height) / 2, .toNearestOrEven),
                                  width: upSize.width, height: upSize.height)
                down.frame = NSRect(x: downX, y: pixelRounded((height - downSize.height) / 2, .toNearestOrEven),
                                    width: downSize.width, height: downSize.height)
            }
            return NSSize(width: usedWidth, height: height)
        }

        override func accessibilityChildren() -> [Any]? {
            NSAccessibility.unignoredChildren(from: [toggle, up, down])
        }
    }

    private final class AlternateCheckBox: HostView, PluginSheetMeasuring {
        private let button = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        private let iconView: MenuItemIconImageView
        private let titleLabel: HostLabel
        private let explanationLabel: PluginSheetParagraph?
        private let parameterLabel: HostLabel
        private let onChange: (Bool) -> Void
        private let labelText: String
        private let checkboxGap: CGFloat = 5

        var isOn: Bool {
            get { button.state == .on }
            set {
                let target: NSControl.StateValue = newValue ? .on : .off
                if button.state != target { button.state = target }
                setAccessibilityValue(NSNumber(value: newValue ? 1 : 0))
            }
        }

        init(command: CommandDeclaration, icon: MenuItemIcon, onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            labelText = localized("Alternate Action \(command.title)")
            iconView = MenuItemIconImageView(icon: icon, side: 16, symbolPointSize: 13)
            titleLabel = HostLabel(command.title)
            explanationLabel = command.explanation.map { PluginSheetParagraph($0, typography: .caption) }
            parameterLabel = pluginSheetLabel(
                command.isConfigurable ? localized("Supports parameters") : localized("No parameters"),
                .caption, color: .secondaryLabelColor
            )
            super.init()
            button.target = self
            button.action = #selector(toggled)
            button.setAccessibilityElement(false)
            button.cell?.setAccessibilityElement(false)
            titleLabel.accessibilityKind = .hidden
            parameterLabel.accessibilityKind = .hidden
            explanationLabel?.setAccessibilityElement(false)
            for child in [button, iconView, titleLabel, parameterLabel] { addSubview(child) }
            if let explanationLabel { addSubview(explanationLabel) }
            setAccessibilityElement(true)
            setAccessibilityRole(.checkBox)
            setAccessibilityLabel(labelText)
            setAccessibilityChildren([])
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func hostEnvironmentDidChange() {
            super.hostEnvironmentDidChange()
            iconView.symbolPointSize = 13 * hostEnvironment.textScale
            invalidateIntrinsicContentSize()
            needsLayout = true
        }

        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if button.frame.contains(point) {
                button.mouseDown(with: event)
            } else {
                button.performClick(nil)
            }
        }

        func size(forWidth width: CGFloat) -> NSSize { measure(width: width, place: false) }

        override var intrinsicContentSize: NSSize {
            size(forWidth: bounds.width > 0 ? bounds.width : .infinity)
        }

        override func layout() {
            super.layout()
            _ = measure(width: bounds.width, place: true)
        }

        private func measure(width: CGFloat, place: Bool) -> NSSize {
            let boxSize = button.intrinsicContentSize
            let contentX = boxSize.width + checkboxGap
            let contentWidth = max(1, width - contentX)

            let iconSize = iconView.intrinsicContentSize
            let iconGap: CGFloat = 8
            let titleWidth = max(1, contentWidth - iconSize.width - iconGap)
            let titleSize = titleLabel.size(forWidth: titleWidth)
            let headerHeight = max(iconSize.height, titleSize.height)
            let headerWidth = iconSize.width + iconGap + titleSize.width

            var y = headerHeight
            var maxContentWidth = headerWidth

            let explanationSize = explanationLabel?.size(forWidth: contentWidth)
            if let explanationSize {
                y += 2 + explanationSize.height
                maxContentWidth = max(maxContentWidth, explanationSize.width)
            }
            let parameterSize = parameterLabel.size(forWidth: contentWidth)
            y += 2 + parameterSize.height
            maxContentWidth = max(maxContentWidth, parameterSize.width)

            let totalHeight = max(boxSize.height, y)
            if place {
                let boxY = pixelRounded((headerHeight - boxSize.height) / 2, .toNearestOrEven)
                button.frame = NSRect(x: 0, y: boxY, width: boxSize.width, height: boxSize.height)

                let contentY = pixelRounded((totalHeight - y) / 2, .toNearestOrEven)
                let iconY = pixelRounded(contentY + (headerHeight - iconSize.height) / 2)
                let titleY = contentY + pixelRounded((headerHeight - titleSize.height) / 2, .toNearestOrEven)
                iconView.frame = NSRect(x: contentX, y: iconY, width: iconSize.width, height: iconSize.height)
                titleLabel.frame = NSRect(x: contentX + iconSize.width + iconGap, y: titleY,
                                          width: titleSize.width, height: titleSize.height)

                var rowY = contentY + headerHeight
                if let explanationLabel, let explanationSize {
                    rowY += 2
                    let top = pixelRounded(rowY)
                    explanationLabel.frame = NSRect(x: contentX, y: top, width: explanationSize.width,
                                                    height: pixelRounded(rowY + explanationSize.height) - top)
                    rowY += explanationSize.height
                }
                rowY += 2
                let paramTop = pixelRounded(rowY)
                parameterLabel.frame = NSRect(x: contentX, y: paramTop, width: parameterSize.width,
                                              height: pixelRounded(rowY + parameterSize.height) - paramTop)
            }
            return NSSize(width: min(width, contentX + maxContentWidth), height: totalHeight)
        }

        override func isAccessibilityEnabled() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
        override func accessibilityLabel() -> String? { labelText }
        override func accessibilityTitle() -> String? { nil }
        override func accessibilityValue() -> Any? { NSNumber(value: isOn ? 1 : 0) }
        override func accessibilityChildren() -> [Any]? { [] }
        override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
        override func accessibilityPerformPress() -> Bool {
            button.performClick(nil)
            return true
        }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            switch attribute {
            case .role: return NSAccessibility.Role.checkBox.rawValue
            case .description: return labelText
            case .title: return nil
            case .value: return NSNumber(value: isOn ? 1 : 0)
            case .enabled: return NSNumber(value: true)
            case .children: return []
            default: return super.accessibilityAttributeValue(attribute)
            }
        }

        @objc private func toggled() {
            let enabled = button.state == .on
            setAccessibilityValue(NSNumber(value: enabled ? 1 : 0))
            onChange(enabled)
        }
    }
}
