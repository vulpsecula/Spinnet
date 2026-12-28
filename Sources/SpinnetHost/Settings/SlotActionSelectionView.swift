import AppKit
import SpinnetCore

final class SlotActionSelectionView: PluginSheetStack {
    private let draft: MenuItemConfigurationDraft
    private let plugin: PluginManifest
    private let primaryLabel = HostLabel(localized("Primary Action"), style: HostStyle.Settings.Font.body)
    private let primaryPopUp: PluginSheetPopUp
    private let primaryRow: PluginSheetRow
    private lazy var alternateHeader = PluginLibraryLine([alternateHeading, alternateCount], spacing: HostStyle.Settings.Space.s2, flexible: 0)
    private let section = SlotConfigurationSectionView(title: localized("Actions"))
    private let alternateHeading = HostLabel(localized("Alternate Actions"), style: HostStyle.Settings.Font.bodyStrong)
    private let alternateCount = HostLabel(style: HostStyle.Settings.Font.bodyRegular, color: HostStyle.Chrome.secondary)
    private var alternateRows: [CommandID: AlternateRow] = [:]

    init?(draft: MenuItemConfigurationDraft, plugin: PluginManifest) {
        guard plugin.commands.count > 1 else { return nil }
        self.draft = draft
        self.plugin = plugin
        primaryPopUp = PluginSheetPopUp(titles: plugin.commands.map(\.title), label: primaryLabel)
        primaryRow = PluginSheetRow([(primaryLabel, .remaining), (primaryPopUp, .fixed(HostStyle.Settings.librarySearchWidth))], spacing: HostStyle.Settings.Space.s3)
        super.init([section], spacing: 0, fillsWidth: true)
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
        primaryPopUp.toolTip = draft.command(draft.primaryCommandID)?.explanation
        let alternates = draft.alternateCommands
        let enabled = alternates.filter { draft.isAlternateEnabled($0.id) }.count
        alternateCount.text = enabled == 0 ? "" : String(enabled)
        let rows = alternates.map { command in
            let row = alternateRows[command.id] ?? AlternateRow(command: command, draft: draft)
            alternateRows[command.id] = row
            row.update(draft: draft)
            return row
        }
        section.setRows([primaryRow, alternateHeader] + rows)
        invalidateSheetLayout()
    }

    private func updateMenuIcons() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.isDark
            for (index, command) in plugin.commands.enumerated() {
                guard let item = primaryPopUp.item(at: index) else { continue }
                item.showIcon(Self.menuImage(for: draft.icon(for: command.id), side: NSMenuItem.iconSide, dark: isDark))
            }
        }
    }

    private static func menuImage(for icon: MenuItemIcon, side: CGFloat, dark: Bool) -> NSImage? {
        if let picture = icon.picture,
           let source = PackagePictures.image(of: picture, isDark: dark),
           source.size.width > 0, source.size.height > 0 {
            let scale = side / max(source.size.width, source.size.height)
            source.size = NSSize(width: source.size.width * scale, height: source.size.height * scale)
            source.isTemplate = picture.isTemplate
            return source
        }
        if let lucide = icon.lucide { return lucide.image(size: side) }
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
            toggle = AlternateCheckBox(command: command) { enabled in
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
            toggle.icon = draft.icon(for: command.id)
            up.isEnabled = draft.canMoveAlternate(command.id, by: -1)
            down.isEnabled = draft.canMoveAlternate(command.id, by: 1)
        }

        func size(forWidth width: CGFloat) -> NSSize { measure(width: width, place: false) }

        override var intrinsicContentSize: NSSize {
            size(forWidth: bounds.width > 0 ? bounds.width : .infinity).asOwnSize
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
        private let iconView = NSImageView()
        private let titleLabel: HostLabel
        private let parameterLabel: HostLabel?
        private let onChange: (Bool) -> Void
        private let labelText: String
        private let gap = HostStyle.Settings.Space.s3

        var icon: MenuItemIcon? { didSet { if icon != oldValue { updateIcon() } } }

        var isOn: Bool {
            get { button.state == .on }
            set {
                let target: NSControl.StateValue = newValue ? .on : .off
                if button.state != target { button.state = target }
                setAccessibilityValue(NSNumber(value: newValue ? 1 : 0))
            }
        }

        init(command: CommandDeclaration, onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            labelText = localized("Alternate Action \(command.title)")
            titleLabel = HostLabel(command.title, style: HostStyle.Settings.Font.body)
            parameterLabel = command.isConfigurable
                ? HostLabel(localized("Supports parameters"), style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
                : nil
            super.init()
            button.target = self
            button.action = #selector(toggled)
            button.setAccessibilityElement(false)
            button.cell?.setAccessibilityElement(false)
            titleLabel.accessibilityKind = .hidden
            parameterLabel?.accessibilityKind = .hidden
            button.showKeyboardFocusOnly()
            toolTip = command.explanation
            setAccessibilityHelp(command.explanation)
            iconView.imageScaling = .scaleProportionallyDown
            iconView.contentTintColor = HostStyle.Chrome.label
            iconView.setAccessibilityElement(false)
            for child in [button, iconView, titleLabel, parameterLabel].compactMap({ $0 }) { addSubview(child) }
            answerPointer(.row(radius: HostStyle.Settings.Radius.xs, inset: NSSize(width: -6, height: -3)))
            setAccessibilityElement(true)
            setAccessibilityRole(.checkBox)
            setAccessibilityLabel(labelText)
            setAccessibilityChildren([])
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func hostEnvironmentDidChange() {
            super.hostEnvironmentDidChange()
            invalidateIntrinsicContentSize()
            needsLayout = true
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateIcon()
        }

        private func updateIcon() {
            iconView.image = icon?.menuImage(side: NSMenuItem.iconSide, appearance: effectiveAppearance)
        }

        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if button.frame.contains(point) {
                pointerFeedback?.hold { button.mouseDown(with: event) }
            } else {
                pointerFeedback?.follow(event)
                button.performClick(nil)
            }
        }

        override func mouseDragged(with event: NSEvent) { pointerFeedback?.follow(event) }
        override func mouseUp(with event: NSEvent) { pointerFeedback?.follow(event) }

        func size(forWidth width: CGFloat) -> NSSize { measure(width: width, place: false) }

        override var intrinsicContentSize: NSSize {
            size(forWidth: bounds.width > 0 ? bounds.width : .infinity).asOwnSize
        }

        override func layout() {
            super.layout()
            _ = measure(width: bounds.width, place: true)
        }

        private func measure(width: CGFloat, place: Bool) -> NSSize {
            let boxSize = button.intrinsicContentSize
            let iconX = boxSize.width + gap, iconSide = NSMenuItem.iconSide
            let contentX = iconX + iconSide + gap
            let contentWidth = max(1, width - contentX)
            let titleSize = titleLabel.size(forWidth: contentWidth)
            let parameterSize = parameterLabel?.size(forWidth: contentWidth) ?? .zero
            let textHeight = titleSize.height + (parameterLabel == nil ? 0 : 1 + parameterSize.height)
            let height = max(boxSize.height, iconSide, textHeight)
            if place {
                button.frame = NSRect(x: 0, y: (height - boxSize.height) / 2, width: boxSize.width, height: boxSize.height)
                iconView.frame = NSRect(x: iconX, y: pixelRounded((height - iconSide) / 2), width: iconSide, height: iconSide)
                titleLabel.frame = NSRect(x: contentX, y: pixelRounded((height - textHeight) / 2),
                                          width: titleSize.width, height: titleSize.height)
                parameterLabel?.frame = NSRect(x: contentX, y: titleLabel.frame.maxY + 1,
                                               width: parameterSize.width, height: parameterSize.height)
            }
            return NSSize(width: min(width, contentX + max(titleSize.width, parameterSize.width)), height: height)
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
