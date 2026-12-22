import AppKit
import SpinnetCore

/// The Try It step's column: what to do, ticked off as the user really does
/// it, and what still stands in the way.
final class WelcomeGuidePracticeView: WelcomeGuideColumnView {
    private let practice: WelcomeGuidePracticeModel
    private let officialPlugins: OfficialPluginInstallModel
    private let privacy: PrivacyPermissionsModel
    private let trigger: MenuTriggerModel
    private let practiceMenu: () -> WelcomeGuideMenu
    private let content = PrivacyVerticalLayout()
    private var partRows: [WelcomeGuideRowView] = []
    private var shownParts: [WelcomeGuidePracticeModel.Part] = []
    private var shownMenu: WelcomeGuideMenu?
    private let installing = WelcomeGuideRowView(.working, title: localized("Installing Plugins…"),
                                                 detail: WelcomeGuideStep.installsUnderWayNote)
    private let failed = WelcomeGuideRowView(.attention, title: "")
    private let permission: PermissionRowView
    private let installingCard: NSView
    private let failedCard: NSView
    private let permissionCard: NSView

    init(practice: WelcomeGuidePracticeModel, officialPlugins: OfficialPluginInstallModel, privacy: PrivacyPermissionsModel,
         trigger: MenuTriggerModel, menu: @escaping () -> WelcomeGuideMenu, openURL: @escaping (URL) -> Bool) {
        self.practice = practice
        self.officialPlugins = officialPlugins
        self.privacy = privacy
        self.trigger = trigger
        practiceMenu = menu
        permission = WelcomeGuidePermissionsView.makeRow(.accessibility, privacy: privacy, openURL: openURL,
                                                         actions: PermissionActionColumn())
        func card(_ row: NSView) -> NSView {
            let content = PrivacyVerticalLayout()
            content.append(row)
            return PrivacyCardLayout(content: content)
        }
        installingCard = card(installing)
        failedCard = card(failed)
        permissionCard = card(permission)
        super.init()
        appendText(localized("Now run Spinnet for real. Everything you do on the left works the same way in any App."))
        append(PrivacyCardLayout(content: content), bottom: HostStyle.Settings.Space.s3)
        for card in [installingCard, failedCard, permissionCard] { append(card, bottom: HostStyle.Settings.Space.s3) }
        updatePractice()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updatePractice() {
        let menu = practiceMenu()
        if partRows.isEmpty || shownParts != practice.parts || shownMenu != menu {
            shownParts = practice.parts
            shownMenu = menu
            partRows = shownParts.enumerated().map { index, part in
                let row = WelcomeGuideRowView(.number(index + 1), title: part.title)
                let slot = part == .copy ? menu.copySlot : part == .paste ? menu.pasteSlot : nil
                // Where on the ring to look.
                if let slot { row.setTrailing(PluginSlotLocatorView(slotCount: menu.slotCount, litSlots: [slot + 1], side: 20)) }
                return row
            }
            Self.fill(content, with: partRows)
        }
        let granted = privacy.accessibilityPermissionGranted
        for (index, part) in shownParts.enumerated() {
            let done = practice.done.contains(part)
            partRows[index].update(done ? .done : .number(index + 1), title: part.title, detail: detail(part, granted: granted),
                                   isCurrent: practice.current == part)
        }
        let installs = officialPlugins.hasInstallsUnderWay
        let failures = officialPlugins.failedNames
        let visible = [(installingCard, installs), (failedCard, !installs && !failures.isEmpty), (permissionCard, !granted)]
        failed.update(.attention, title: WelcomeGuideStep.failedInstallsNote(failures))
        WelcomeGuidePermissionsView.update(permission, for: .accessibility, privacy: privacy)
        if visible.contains(where: { $0.0.isHidden == $0.1 }) {
            for (card, shows) in visible { card.isHidden = !shows }
            invalidatePrivacyLayout()
        }
    }

    private func detail(_ part: WelcomeGuidePracticeModel.Part, granted: Bool) -> String {
        let release = trigger.runsOnRelease(accessibilityGranted: granted)
        switch part {
        case .openMenu: return trigger.openingInstruction(accessibilityGranted: granted)
        case .copy:
            return release ? localized("Click it, or keep holding, move to it and let go. The highlighted text is copied.")
                : localized("Click it. The highlighted text is copied.")
        case .paste: return localized("The text lands in the empty box.")
        case .runAnything:
            return release ? localized("Click it, or keep holding, move to it and let go.") : localized("Click it.")
        }
    }
}

/// The Try It step's stage: a text to copy and a box to paste it into, with
/// a line at the foot saying what to do next. The real Menu opens over it.
final class WelcomeGuidePracticeStageView: HostView, NSTextViewDelegate {
    private let practice: WelcomeGuidePracticeModel
    private let trigger: MenuTriggerModel
    private let privacy: PrivacyPermissionsModel
    private let glass = StageGlassView(cornerRadius: HostStyle.Settings.Radius.x2l, veil: 0.62)
    private let source = WelcomeGuidePracticeTextCard(title: localized("Text to copy"), text: localized("Hello! You copied this with your own Menu."))
    private let box = WelcomeGuidePracticeTextCard(title: localized("Empty box"), text: nil)
    private let hint = StageHintChipView()
    private var focused: WelcomeGuidePracticeModel.Part??

    init(practice: WelcomeGuidePracticeModel, trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel) {
        self.practice = practice
        self.trigger = trigger
        self.privacy = privacy
        super.init()
        setAccessibilityElement(false)
        box.textView.delegate = self
        for view in [glass, source, box, hint] { addSubview(view) }
        updatePractice()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func setStageSpace(_ space: NSView) {
        glass.setEditorStageSpace(space)
        hint.setStageSpace(space)
    }

    func updatePractice() {
        let needsText = practice.parts.contains(.copy)
        for view in [glass, source, box] as [NSView] { view.isHidden = !needsText }
        let text: String = switch practice.current {
        case .openMenu?:
            trigger.openingInstructions(accessibilityGranted: privacy.accessibilityPermissionGranted).first
                ?? trigger.openingInstruction(accessibilityGranted: privacy.accessibilityPermissionGranted)
        case let part?: part.title
        // Without Accessibility, or before the Plugins are in, there is
        // nothing to run yet.
        case nil: practice.ranAction ? localized("That’s it. The same works in every App.") : localized("The Menu opened")
        }
        if hint.text != text {
            hint.text = text
            needsLayout = true
        }
        focusForPractice()
    }

    /// The Menu acts on what has the keyboard: the highlighted text to copy,
    /// then the box to paste into.
    private func focusForPractice() {
        guard let window, focused != .some(practice.current) else { return }
        focused = .some(practice.current)
        switch practice.current {
        case .openMenu?, .copy?, .runAnything?:
            window.makeFirstResponder(source.textView)
            source.textView.selectAll(nil)
        case .paste?:
            window.makeFirstResponder(box.textView)
        case nil: break
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focused = nil
        DispatchQueue.main.async { [weak self] in self?.focusForPractice() }
    }

    func textDidChange(_ notification: Notification) {
        practice.boxDidChange(to: box.textView.string)
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s2
        let width = min(440, bounds.width - 2 * HostStyle.Settings.Space.s6)
        let cardWidth = width - 2 * inset
        let heights = [source, box].map { $0.height(forWidth: cardWidth) }
        let height = heights.reduce(0, +) + 3 * inset
        let x = pixelRounded((bounds.width - width) / 2), y = pixelRounded((bounds.height - height) / 2)
        glass.frame = NSRect(x: x, y: y, width: width, height: height)
        source.frame = NSRect(x: x + inset, y: y + inset, width: cardWidth, height: heights[0])
        box.frame = NSRect(x: x + inset, y: source.frame.maxY + inset, width: cardWidth, height: heights[1])
        let size = hint.intrinsicContentSize
        hint.frame = NSRect(x: pixelRounded((bounds.width - size.width) / 2),
                            y: pixelRounded(bounds.height - HostStyle.Settings.Space.s5 - size.height),
                            width: size.width, height: size.height)
    }
}

/// A solid card in the practice's glass panel: a label over a text view.
private final class WelcomeGuidePracticeTextCard: HostView {
    let textView: NSTextView
    private let title: HostLabel

    init(title: String, text: String?) {
        self.title = HostLabel(title, style: HostStyle.Settings.Font.bodySmMedium, color: HostStyle.Chrome.secondary)
        textView = text == nil ? NSTextView() : WelcomeGuidePracticeSourceView()
        super.init()
        setAccessibilityElement(false)
        self.title.accessibilityKind = .hidden
        layer?.cornerRadius = HostStyle.Settings.Radius.lg
        layer?.cornerCurve = .continuous
        textView.isRichText = false
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = false
        textView.isEditable = text == nil
        textView.isSelectable = true
        textView.string = text ?? ""
        textView.setAccessibilityLabel(title)
        addSubview(self.title)
        addSubview(textView)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.Chrome.glass(1).cgColor
        textView.textColor = HostStyle.Chrome.label
    }

    override func applyModelState() {
        textView.font = HostStyle.TextStyle.sheetTitle.nsFont(scale: hostEnvironment.textScale)
        superview?.needsLayout = true
    }

    private var textHeight: CGFloat {
        // Two lines, so the paste has room in the same card at every size.
        2 * ceil((textView.font ?? HostStyle.Font.sheetTitle).boundingRectForFont.height)
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        3 * HostStyle.Settings.Space.s3 + title.intrinsicContentSize.height + textHeight
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s4
        let titleHeight = title.intrinsicContentSize.height
        title.frame = NSRect(x: inset, y: HostStyle.Settings.Space.s3, width: bounds.width - 2 * inset, height: titleHeight)
        textView.frame = NSRect(x: inset, y: title.frame.maxY + HostStyle.Settings.Space.s2, width: bounds.width - 2 * inset,
                                height: textHeight)
    }
}

/// The text to copy: a click anywhere highlights all of it again, so there
/// is always something for the Menu to copy.
private final class WelcomeGuidePracticeSourceView: NSTextView {
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        selectAll(nil)
    }
}
