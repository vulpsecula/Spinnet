import AppKit
import SpinnetCore

/// The Appearance page's scrolling controls and fixed foot in Editor Mode.
final class AppearanceSettingsPanelView: HostView {
    private let appearanceModel: MenuAppearanceModel
    private let trigger: MenuTriggerModel

    private let scrollView = AppearanceScrollView()
    private let document = PluginLibraryStack()
    private let foot = HostView()
    private var shortcutMonitor: Any?

    private let theme: AppearanceThemeTiles
    private let size: MenuSizeControlView
    private let names: AppearanceSegmentGroup
    private let typeface: MenuFontPopUpButton
    private let weight: AppearanceMenuCapsuleButton
    private let fontSize: AppearanceMenuCapsuleButton
    private let alternateActions: AppearanceSegmentGroup
    private let textSize: AppearanceSegmentGroup
    private let motion = AppearanceMotionSwitch()
    private let undo: SettingsPaletteButton
    private let redo: SettingsPaletteButton
    private let reset: PanelPillButton

    private static let alternateModes: [AlternateActionMode] = [.rightClick, .alternateRing]

    init(appearance: MenuAppearanceModel, trigger: MenuTriggerModel) {
        appearanceModel = appearance
        self.trigger = trigger

        let themes = MenuAppearanceConfiguration.themeOptions
        theme = AppearanceThemeTiles(titles: themes.map { localized(key: $0) }) { appearance.theme = themes[$0] }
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

        undo = SettingsPaletteButton(icon: .arrowUUpLeft, iconSize: 16, diameter: HostStyle.Settings.Control.sm,
                                     label: localized("Undo Appearance change"), glass: true, action: appearance.undo)
        redo = SettingsPaletteButton(icon: .arrowUUpRight, iconSize: 16, diameter: HostStyle.Settings.Control.sm,
                                     label: localized("Redo Appearance change"), glass: true, action: appearance.redo)
        reset = PanelPillButton(title: localized("Reset…"), prominent: false, action: appearance.reset)
        super.init()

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
        document.alignment = .fill
        document.insets.bottom = HostStyle.Settings.Space.s2
        let menu = SettingsGroupedRowsView([
            Self.inset(size, horizontal: HostStyle.Settings.Space.s4, vertical: HostStyle.Settings.Space.s2),
            AppearanceControlRow(localized("Menu Item Names"), control: names, preferredWidth: 210),
            AppearanceControlRow(localized("Alternate Actions"), control: alternateActions, preferredWidth: 210)
        ])
        let font = SettingsGroupedRowsView([
            AppearanceControlRow(localized("Typeface"), control: typeface, preferredWidth: 85),
            AppearanceControlRow(localized("Weight"), control: weight),
            AppearanceControlRow(localized("Size"), control: fontSize)
        ])
        let settings = SettingsGroupedRowsView([
            AppearanceControlRow(localized("Text Size"), control: textSize, preferredWidth: 268),
            AppearanceControlRow(localized("Reduce Motion"), control: motion, preferredWidth: HostStyle.Settings.switchSize.width)
        ])
        document.setViews([
            PluginLibrarySectionView(title: localized("Menu Theme"), count: nil, content: theme),
            PluginLibrarySectionView(title: localized("Menu"), count: nil, content: menu),
            PluginLibrarySectionView(title: localized("Menu Font"), count: nil, content: font),
            PluginLibrarySectionView(title: localized("Settings Window"), count: nil, content: settings)
        ], spacing: 18)
        [undo, redo, reset].forEach(foot.addSubview)

        observe(appearance)
        observe(trigger)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        theme.selectedIndex = MenuAppearanceConfiguration.themeOptions.firstIndex(of: appearanceModel.theme) ?? -1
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
        for chooser in [typeface, weight, fontSize] { chooser.isEnabled = !namesHidden }
        motion.state = appearanceModel.reducesMotion ? .on : .off
        undo.isEnabled = appearanceModel.canUndo
        redo.isEnabled = appearanceModel.canRedo
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let gap = HostStyle.Settings.Space.s2
        let width = bounds.width
        let height = max(HostStyle.Settings.Control.sm, reset.intrinsicContentSize.height)
        let documentHeight = document.measure(width: width).height
        // The footer follows the last card and stays visible while the cards scroll.
        let top = max(0, min(bounds.height - height, documentHeight + HostStyle.Settings.Space.s2_5))
        scrollView.frame = NSRect(x: 0, y: 0, width: width, height: max(0, top - gap))
        document.frame.size = NSSize(width: width, height: documentHeight)
        foot.frame = NSRect(x: 0, y: top, width: width, height: height)
        for (index, button) in [undo, redo].enumerated() {
            let side = HostStyle.Settings.Control.sm
            button.frame = NSRect(x: CGFloat(index) * (side + gap), y: pixelRounded((height - side) / 2),
                                  width: side, height: side)
        }
        let resetSize = reset.intrinsicContentSize
        reset.frame = NSRect(x: width - resetSize.width, y: 0, width: resetSize.width, height: height)
    }

    private static func inset(_ view: NSView, horizontal: CGFloat, vertical: CGFloat) -> PluginLibraryLine {
        let row = PluginLibraryLine([view], spacing: 0, flexible: 0)
        row.insets = NSEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        return row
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

private final class AppearanceControlRow: PluginLibraryLayout {
    private let label: HostLabel
    private let control: NSView
    private let preferredWidth: CGFloat?

    init(_ title: String, control: NSView, preferredWidth: CGFloat? = nil) {
        label = HostLabel(title, style: HostStyle.Settings.Font.body)
        self.control = control
        self.preferredWidth = preferredWidth
        super.init()
        addSubview(label)
        addSubview(control)
        if control is MenuFontPopUpButton {
            control.wantsLayer = true
            control.layer?.cornerRadius = HostStyle.Settings.Radius.sm
            refreshLayerColors()
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func dimensions(width: CGFloat) -> (label: NSSize, control: NSSize, height: CGFloat) {
        let inset = HostStyle.Settings.Space.s4
        let contentWidth = max(1, width - 2 * inset)
        let minimumLabel = min(label.intrinsicContentSize.width, contentWidth * 0.4)
        let size = control.intrinsicContentSize
        let width = min(preferredWidth ?? size.width, max(1, contentWidth - minimumLabel - HostStyle.Settings.Space.s2))
        let height = control is AppearanceMotionSwitch ? HostStyle.Settings.switchSize.height : max(HostStyle.Settings.Control.sm, size.height)
        let labelSize = label.size(forWidth: max(1, contentWidth - width - HostStyle.Settings.Space.s2))
        return (labelSize, NSSize(width: width, height: height),
                max(HostStyle.Settings.Control.lg, max(labelSize.height, height) + 2 * HostStyle.Settings.Space.s2))
    }

    override func measure(width: CGFloat) -> NSSize {
        let width = width.isFinite ? width : HostStyle.Settings.sideColumnWidth
        return NSSize(width: width, height: dimensions(width: width).height)
    }

    override func placeContent() {
        let sizes = dimensions(width: bounds.width)
        let inset = HostStyle.Settings.Space.s4
        place(label, x: inset, y: (bounds.height - sizes.label.height) / 2, width: sizes.label.width, height: sizes.label.height)
        place(control, x: bounds.width - inset - sizes.control.width, y: (bounds.height - sizes.control.height) / 2,
              width: sizes.control.width, height: sizes.control.height)
    }

    override func updateLayerColors() {
        if control is MenuFontPopUpButton { control.layer?.backgroundColor = HostStyle.Chrome.glass(1).cgColor }
    }
}
