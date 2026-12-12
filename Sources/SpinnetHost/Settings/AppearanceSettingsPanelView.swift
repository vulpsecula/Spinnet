import AppKit
import SpinnetCore

/// The Appearance page's scrolling controls and fixed foot in Editor Mode.
final class AppearanceSettingsPanelView: HostView {
    private let appearanceModel: MenuAppearanceModel
    private let trigger: MenuTriggerModel

    private let scrollView = AppearanceScrollView()
    private let document = HostView()
    private let fontSection = HostView()
    private let fontWell = SettingsCapsuleLayer()
    private let foot = HostView()
    private let settingsRule = CALayer()
    private let footRule = CALayer()
    private var shortcutMonitor: Any?

    private let heading = HostLabel(localized("Menu Appearance"), style: HostTextStyle(size: 15, weight: .bold),
                                    color: HostStyle.Chrome.label)
    private let subtitle = HostLabel(localized("Shared by Editor and Runtime modes."), style: HostTextStyle(size: 12),
                                     color: HostStyle.Chrome.secondary)
    private let settingsHeading = HostLabel(localized("Settings Window"), style: HostTextStyle(size: 13, weight: .semibold),
                                            color: HostStyle.Chrome.label)
    private let theme: AppearanceSegmentGroup
    private let size: MenuSizeControlView
    private let names: AppearanceSegmentGroup
    private let typeface: MenuFontPopUpButton
    private let weight: AppearanceMenuCapsuleButton
    private let fontSize: AppearanceMenuCapsuleButton
    private let alternateActions: AppearanceSegmentGroup
    private let textSize: AppearanceSegmentGroup
    private let motion = AppearanceMotionSwitch()
    private let motionLabel = HostLabel(localized("Reduce Motion"), style: HostTextStyle(size: 13))
    private let typefaceLabel = HostLabel(localized("Typeface"), style: HostTextStyle(size: 13))
    private let weightLabel = HostLabel(localized("Weight"), style: HostTextStyle(size: 13))
    private let sizeLabel = HostLabel(localized("Size"), style: HostTextStyle(size: 13))

    private let check = HostIconView(.checkCircle, size: 14, color: HostStyle.rgb(0x1E9E4A))
    private let saved = HostLabel(localized("Changes save automatically"), style: HostTextStyle(size: 11.5),
                                  color: HostStyle.Chrome.secondary)
    private let undo: SettingsPaletteButton
    private let redo: SettingsPaletteButton
    private let reset: PanelPillButton

    private let themeLabel = HostLabel.panelSectionLabel(localized("Menu Theme"))
    private let menuSizeLabel = HostLabel.panelSectionLabel(localized("Menu Size"))
    private let namesLabel = HostLabel.panelSectionLabel(localized("Menu Item Names"))
    private let fontLabel = HostLabel.panelSectionLabel(localized("Menu Font"))
    private let alternateActionsLabel = HostLabel.panelSectionLabel(localized("Alternate Actions"))
    private let textSizeLabel = HostLabel.panelSectionLabel(localized("Text Size"))
    private let motionSectionLabel = HostLabel.panelSectionLabel(localized("Motion"))

    private static let alternateModes: [AlternateActionMode] = [.rightClick, .alternateRing]
    private static let footHeight: CGFloat = 52

    init(appearance: MenuAppearanceModel, trigger: MenuTriggerModel) {
        appearanceModel = appearance
        self.trigger = trigger

        let themes = MenuAppearanceConfiguration.themeOptions
        theme = Self.segments(localized("Menu Theme"), options: themes, value: appearance.theme,
                              title: { localized(key: $0) }) { appearance.theme = $0 }
        size = MenuSizeControlView(appearance: appearance)
        let nameOptions = MenuAppearanceConfiguration.menuItemNamesOptions
        names = Self.segments(localized("Menu Item Names"), options: nameOptions, value: appearance.menuItemNames,
                              title: { localized(key: $0) }) { appearance.menuItemNames = $0 }
        typeface = MenuFontPopUpButton(selection: appearance.font, options: MenuAppearanceConfiguration.fontOptions)
        typeface.onSelect = { appearance.font = $0 }
        let weights = MenuAppearanceConfiguration.fontWeightOptions
        weight = AppearanceMenuCapsuleButton(label: localized("Menu Font Weight"), titles: weights.map { localized(key: $0) },
                                             selectedIndex: weights.firstIndex(of: appearance.fontWeight) ?? -1) {
            appearance.fontWeight = weights[$0]
        }
        let sizes = MenuAppearanceConfiguration.fontSizeOptions
        let selectedSize = MenuAppearanceConfiguration.normalizedFontSize(appearance.fontSize)
        fontSize = AppearanceMenuCapsuleButton(label: localized("Menu Font Size"), titles: sizes.map(Self.fontSizeTitle),
                                               selectedIndex: sizes.firstIndex(of: selectedSize) ?? -1) {
            appearance.fontSize = String(sizes[$0])
        }
        alternateActions = Self.segments(localized("Alternate Actions"), options: Self.alternateModes,
                                         value: trigger.alternateActionMode,
                                         title: { $0 == .rightClick ? localized("Right Click") : localized("Alternate Ring") }) {
            trigger.alternateActionMode = $0
        }
        textSize = Self.segments(localized("Text Size"), options: HostTextScale.options, value: appearance.textScale,
                                 title: { "\(Int(($0 * 100).rounded()))%" }) { appearance.textScale = $0 }

        undo = SettingsPaletteButton(icon: .arrowUUpLeft, iconSize: 16, diameter: 28,
                                     label: localized("Undo Appearance change"), action: appearance.undo)
        redo = SettingsPaletteButton(icon: .arrowUUpRight, iconSize: 16, diameter: 28,
                                     label: localized("Redo Appearance change"), action: appearance.redo)
        reset = PanelPillButton(title: localized("Reset…"), prominent: false, action: appearance.reset)
        super.init()

        heading.tracking = -0.15
        heading.accessibilityKind = .heading
        settingsHeading.accessibilityKind = .heading
        motion.setAccessibilityLabel(localized("Reduce Motion"))
        motion.target = self
        motion.action = #selector(changeMotion)
        reset.setAccessibilityLabel(localized("Reset Appearance"))
        reset.setAccessibilityTitle("")
        reset.cell?.setAccessibilityTitle("")

        scrollView.drawsBackground = false
        scrollView.installHostScroller()
        scrollView.documentView = document
        addSubview(scrollView)
        addSubview(foot)
        [heading, subtitle, themeLabel, theme, menuSizeLabel, size, namesLabel, names, fontSection,
         alternateActionsLabel, alternateActions, settingsHeading, textSizeLabel, textSize, motionSectionLabel,
         motionLabel, motion].forEach(document.addSubview)
        [fontLabel, typefaceLabel, typeface, weightLabel, weight, sizeLabel, fontSize].forEach(fontSection.addSubview)
        [check, saved, undo, redo, reset].forEach(foot.addSubview)
        fontSection.layer?.insertSublayer(fontWell, at: 0)
        document.layer?.addSublayer(settingsRule)
        foot.layer?.addSublayer(footRule)

        refreshLayerColors()
        observe(appearance)
        observe(trigger)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        theme.control.selectedIndex = MenuAppearanceConfiguration.themeOptions.firstIndex(of: appearanceModel.theme) ?? -1
        names.control.selectedIndex = MenuAppearanceConfiguration.menuItemNamesOptions.firstIndex(of: appearanceModel.menuItemNames) ?? -1
        alternateActions.control.selectedIndex = Self.alternateModes.firstIndex(of: trigger.alternateActionMode) ?? -1
        textSize.control.selectedIndex = HostTextScale.options.firstIndex(of: appearanceModel.textScale) ?? -1
        typeface.selection = appearanceModel.font
        typeface.textScale = hostEnvironment.textScale
        weight.selectedIndex = MenuAppearanceConfiguration.fontWeightOptions.firstIndex(of: appearanceModel.fontWeight) ?? -1
        fontSize.selectedIndex = MenuAppearanceConfiguration.fontSizeOptions.firstIndex(
            of: MenuAppearanceConfiguration.normalizedFontSize(appearanceModel.fontSize)
        ) ?? -1
        let namesHidden = appearanceModel.menuItemNames == MenuAppearanceConfiguration.MenuItemNames.iconOnly.rawValue
        fontSection.alphaValue = namesHidden ? 0.45 : 1
        for chooser in [typeface, weight, fontSize] { chooser.isEnabled = !namesHidden }
        motion.state = appearanceModel.reducesMotion ? .on : .off
        undo.isEnabled = appearanceModel.canUndo
        redo.isEnabled = appearanceModel.canRedo
    }

    override func layout() {
        super.layout()
        let footTop = max(0, bounds.height - Self.footHeight)
        scrollView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: footTop)
        foot.frame = NSRect(x: 0, y: footTop, width: bounds.width, height: Self.footHeight)
        layoutDocument(width: scrollView.contentSize.width)
        layoutFoot()
    }

    override func updateLayerColors() {
        withoutLayerActions {
            fontWell.setFill(HostStyle.Chrome.well(0.07))
            let line = HostStyle.Chrome.line(0.10).cgColor
            settingsRule.backgroundColor = line
            footRule.backgroundColor = line
        }
    }

    private func layoutDocument(width: CGFloat) {
        let x: CGFloat = 16
        let available = max(0, width - 2 * x)
        var y: CGFloat = 20

        func place(_ view: NSView, height: CGFloat) {
            let top = pixelRounded(y)
            view.frame = NSRect(x: x, y: top, width: available, height: pixelRounded(y + height) - top)
            y += height
        }

        func label(_ view: HostLabel) {
            let size = view.size(forWidth: available)
            view.frame = NSRect(x: x, y: pixelRounded(y), width: min(size.width, available), height: size.height)
            y += size.height
        }

        func section(_ title: HostLabel, _ control: NSView) {
            label(title)
            y += 8
            place(control, height: control.intrinsicContentSize.height)
            y += 18
        }

        label(heading)
        y += 2
        label(subtitle)
        y += 18
        section(themeLabel, theme)
        section(menuSizeLabel, size)
        section(namesLabel, names)

        let fontTitleHeight = fontLabel.size(forWidth: available).height
        let rowHeight = 26 * hostEnvironment.textScale
        place(fontSection, height: fontTitleHeight + 8 + rowHeight * 3 + 8 * 2)
        layoutFontSection(titleHeight: fontTitleHeight, rowHeight: rowHeight)
        y += 18

        section(alternateActionsLabel, alternateActions)
        withoutLayerActions {
            settingsRule.frame = NSRect(x: x, y: pixelRounded(y), width: available, height: 0.5)
        }
        y += 0.5 + 14
        label(settingsHeading)
        y += 12
        section(textSizeLabel, textSize)

        label(motionSectionLabel)
        y += 8
        let switchSize = NSSize(width: 54, height: 24)
        let motionText = motionLabel.size(forWidth: max(0, available - switchSize.width - 8))
        let motionHeight = max(switchSize.height, motionText.height)
        motionLabel.frame = NSRect(x: x, y: pixelRounded(y + (motionHeight - motionText.height) / 2),
                                    width: motionText.width, height: motionText.height)
        motion.frame = NSRect(x: x + available - switchSize.width,
                              y: pixelRounded(y + (motionHeight - switchSize.height) / 2),
                              width: switchSize.width, height: switchSize.height)
        y += motionHeight + 18 + 12
        document.frame.size = NSSize(width: width, height: pixelRounded(y))
    }

    private func layoutFontSection(titleHeight: CGFloat, rowHeight: CGFloat) {
        let width = fontSection.bounds.width
        fontLabel.frame = NSRect(x: 0, y: 0, width: width, height: titleHeight)
        let labelWidth = 72 * hostEnvironment.textScale
        let chooserX = pixelRounded(labelWidth + 10)
        let chooserWidth = max(0, width - chooserX)
        let rows: [(HostLabel, NSView)] = [(typefaceLabel, typeface), (weightLabel, weight), (sizeLabel, fontSize)]
        for (index, (label, chooser)) in rows.enumerated() {
            let y = titleHeight + 8 + CGFloat(index) * (rowHeight + 8)
            let labelSize = label.size(forWidth: labelWidth)
            label.frame = NSRect(x: 0, y: pixelRounded(y + (rowHeight - labelSize.height) / 2),
                                 width: min(labelSize.width, labelWidth), height: labelSize.height)
            let top = pixelRounded(y)
            let row = NSRect(x: chooserX, y: top, width: chooserWidth, height: pixelRounded(y + rowHeight) - top)
            if chooser === typeface {
                withoutLayerActions { fontWell.resize(to: row) }
                let rect = NSRect(x: row.minX + 6, y: row.minY, width: max(0, row.width - 8), height: row.height)
                chooser.frame = chooser.frame(forAlignmentRect: rect)
            } else {
                chooser.frame = row
            }
        }
    }

    private func layoutFoot() {
        let height = Self.footHeight
        let spacing: CGFloat = 6
        var right = foot.bounds.width - 12
        for button in [reset, redo, undo] as [NSButton] {
            let size = button.intrinsicContentSize
            button.frame = NSRect(x: right - size.width, y: pixelRounded((height - size.height) / 2),
                                  width: size.width, height: size.height)
            right -= size.width + spacing
        }
        check.frame = NSRect(x: 16, y: pixelRounded((height - check.size) / 2), width: check.size, height: check.size)
        let left = check.frame.maxX + spacing
        let labelWidth = max(0, right - left)
        let labelSize = saved.size(forWidth: labelWidth)
        saved.frame = NSRect(x: left, y: pixelRounded((height - labelSize.height) / 2),
                             width: labelWidth, height: labelSize.height)
        withoutLayerActions { footRule.frame = NSRect(x: 0, y: 0, width: foot.bounds.width, height: 0.5) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let shortcutMonitor {
            NSEvent.removeMonitor(shortcutMonitor)
            self.shortcutMonitor = nil
        }
        guard window != nil else { return }
        // The field editor can be first responder, so handle these before
        // the key event reaches the window's responder chain.
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleHistoryShortcut(event) == true ? nil : event
        }
    }

    deinit {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
    }

    private func handleHistoryShortcut(_ event: NSEvent) -> Bool {
        guard let window, window.isKeyWindow, event.window === window, !visibleRect.isEmpty,
              !isHiddenOrHasHiddenAncestor, event.charactersIgnoringModifiers?.lowercased() == "z" else { return false }
        switch event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) {
        case .command where appearanceModel.canUndo: appearanceModel.undo()
        case [.command, .shift] where appearanceModel.canRedo: appearanceModel.redo()
        default: return false
        }
        return true
    }

    @objc private func changeMotion() { appearanceModel.reducesMotion = motion.state == .on }

    private static func segments<Value: Equatable>(
        _ label: String, options: [Value], value: Value,
        title: (Value) -> String, select: @escaping (Value) -> Void
    ) -> AppearanceSegmentGroup {
        let control = CapsuleSegmentedControl(titles: options.map(title), selectedIndex: options.firstIndex(of: value) ?? -1,
                                              height: HostStyle.Settings.Control.sm) { select(options[$0]) }
        return AppearanceSegmentGroup(label: label, control: control)
    }

    private static func fontSizeTitle(_ points: Int) -> String {
        points == MenuAppearanceConfiguration.defaultFontSize
            ? localized("\(points) pt (Default)") : localized("\(points) pt")
    }
}

private final class AppearanceScrollView: NSScrollView {
    func installHostScroller() {
        restoreOverlayStyle()
        NotificationCenter.default.addObserver(self, selector: #selector(restoreOverlayStyle),
                                               name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }

    @objc private func restoreOverlayStyle() {
        if !(verticalScroller is HostScroller) { verticalScroller = HostScroller() }
        if !hasVerticalScroller { hasVerticalScroller = true }
        if hasHorizontalScroller { hasHorizontalScroller = false }
        if scrollerStyle != .overlay { scrollerStyle = .overlay }
        if !autohidesScrollers { autohidesScrollers = true }
    }
}

private final class AppearanceSegmentGroup: NSView {
    let control: CapsuleSegmentedControl

    init(label: String, control: CapsuleSegmentedControl) {
        self.control = control
        super.init(frame: .zero)
        addSubview(control)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { control.intrinsicContentSize }

    override func layout() {
        super.layout()
        var frame = bounds
        if control.titles.count == 3, frame.width > 0 {
            // Dividing the usable width into thirds can put the middle
            // title's origin just below a half pixel through round-off.
            // Preserve SwiftUI's tie at that origin without widening the
            // control by a measurable amount.
            frame.size.width = frame.width.nextUp
        }
        control.frame = frame
    }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role { return NSAccessibility.Role.group.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }
}

private final class AppearanceMotionSwitch: NSSwitch {
    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role { return NSAccessibility.Role.checkBox.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }
}
