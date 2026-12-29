import AppKit
import SpinnetCore

final class WelcomeGuidePracticeView: WelcomeGuideColumnView {
    private let practice: WelcomeGuidePracticeModel
    private let privacy: PrivacyPermissionsModel
    private let trigger: MenuTriggerModel
    private let practiceMenu: () -> WelcomeGuideMenu
    private let content = PrivacyVerticalLayout()
    private var partRows: [WelcomeGuideRowView] = []
    private var shownParts: [WelcomeGuidePracticeModel.Part] = []
    private var shownMenu: WelcomeGuideMenu?
    private let permission: PermissionRowView
    private let permissionCard: NSView

    init(practice: WelcomeGuidePracticeModel, privacy: PrivacyPermissionsModel, trigger: MenuTriggerModel,
         menu: @escaping () -> WelcomeGuideMenu, openURL: @escaping (URL) -> Bool) {
        self.practice = practice
        self.privacy = privacy
        self.trigger = trigger
        practiceMenu = menu
        permission = WelcomeGuidePermissionsView.makeRow(.accessibility, privacy: privacy, openURL: openURL,
                                                         actions: PermissionActionColumn())
        let permissionContent = PrivacyVerticalLayout()
        permissionContent.append(permission)
        permissionCard = PrivacyCardLayout(content: permissionContent)
        super.init()
        appendText(localized("Run it once for real. It works the same in any App."))
        append(PrivacyCardLayout(content: content), bottom: HostStyle.Settings.Space.s3)
        append(permissionCard, bottom: HostStyle.Settings.Space.s3)
        updatePractice()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updatePractice() {
        let menu = practiceMenu()
        if partRows.isEmpty || shownParts != practice.parts || shownMenu != menu {
            shownParts = practice.parts
            shownMenu = menu
            partRows = shownParts.enumerated().map { index, part in
                let row = WelcomeGuideRowView(.number(index + 1), title: title(part))
                if let slot = menu.slot(for: part) { row.setTrailing(PluginSlotLocatorView(slotCount: menu.slotCount, litSlots: [slot + 1], side: 20)) }
                return row
            }
            Self.fill(content, with: partRows)
        }
        let granted = privacy.accessibilityPermissionGranted
        for (index, part) in shownParts.enumerated() {
            let done = practice.done.contains(part)
            partRows[index].update(done ? .done : .number(index + 1), title: title(part), detail: detail(part, granted: granted),
                                   isCurrent: practice.current == part)
        }
        WelcomeGuidePermissionsView.update(permission, for: .accessibility, privacy: privacy)
        if permissionCard.isHidden != granted {
            permissionCard.isHidden = granted
            invalidatePrivacyLayout()
        }
    }

    private func title(_ part: WelcomeGuidePracticeModel.Part) -> String { part.title(isFirst: part == practice.firstAction) }

    private func detail(_ part: WelcomeGuidePracticeModel.Part, granted: Bool) -> String {
        let choose = trigger.runsOnRelease(accessibilityGranted: granted)
            ? localized("Click it, or hold, move to it and let go.") : localized("Click it.")
        switch part {
        case .selectText:
            return practice.firstAction == .openLink ? localized("Drag across all of it, link included.") : localized("Drag across all of it.")
        case .openMenu: return trigger.openingInstruction(accessibilityGranted: granted)
        case .paste: return localized("The text lands in the empty box.")
        case .openLink:
            let result = localized("It opens the link in the text you selected.")
            return part == practice.firstAction ? HostLocalization.joiningSentences([choose, result])
                : HostLocalization.joiningSentences([localized("Select the text first."), result])
        case .copy, .runAnything: return choose
        }
    }
}

final class WelcomeGuidePracticeStageView: HostView, NSTextViewDelegate {
    private let practice: WelcomeGuidePracticeModel
    private let trigger: MenuTriggerModel
    private let privacy: PrivacyPermissionsModel
    private let glass = StageGlassView(cornerRadius: HostStyle.Settings.Radius.x2l, veil: 0.62)
    private let source = WelcomeGuidePracticeTextCard(title: localized("Text to copy"), text: localized("Hello! You copied this with your own Menu."))
    private let box = WelcomeGuidePracticeTextCard(title: localized("Empty box"), text: nil)
    private let link = WelcomeGuidePracticeTextCard(
        title: localized("Text with a link"),
        text: localized("Spinnet’s website has more ideas for your Menu. Have a look at \(WelcomeGuidePracticeStageView.website) when you have a minute."))
    static let website = "https://spinnet.vulpsecula.com" // Not localized: a web address
    private let hint = StageHintChipView()
    private var focused: WelcomeGuidePracticeModel.Part??

    init(practice: WelcomeGuidePracticeModel, trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel) {
        self.practice = practice
        self.trigger = trigger
        self.privacy = privacy
        super.init()
        setAccessibilityElement(false)
        for card in [source, box, link] { card.textView.delegate = self }
        for view in [glass, source, box, link, hint] { addSubview(view) }
        updatePractice()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updatePractice() {
        let shown = shownCards
        if cards != shown {
            cards = shown
            glass.isHidden = shown.isEmpty
            for card in [source, box, link] { card.isHidden = !shown.contains(card) }
            needsLayout = true
        }
        let text: String = switch practice.current {
        case .openMenu?:
            trigger.openingInstructions(accessibilityGranted: privacy.accessibilityPermissionGranted).first
                ?? trigger.openingInstruction(accessibilityGranted: privacy.accessibilityPermissionGranted)
        case let part?: part.title(isFirst: part == practice.firstAction)
        case nil: practice.ranAction ? localized("That’s it.") : localized("The Menu opened")
        }
        if hint.text != text {
            hint.text = text
            needsLayout = true
        }
        focusForPractice()
    }

    private var shownCards: [WelcomeGuidePracticeTextCard] {
        let parts = practice.parts
        guard parts.contains(.openLink) else { return parts.contains(.copy) ? [source, box] : [] }
        let isLinkNext = practice.current == .openLink || practice.current == nil
        return isLinkNext || !parts.contains(.copy) ? [link] : [source, box]
    }
    private var cards: [WelcomeGuidePracticeTextCard]?

    private func focusForPractice() {
        guard let window, focused != .some(practice.current) else { return }
        focused = .some(practice.current)
        switch practice.current {
        case .selectText?, .openMenu?, .copy?, .runAnything?, .openLink?:
            window.makeFirstResponder(shownCards.first?.textView ?? source.textView)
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

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let text = notification.object as? NSTextView, text !== box.textView, text === shownCards.first?.textView else { return }
        let selected = (text.string as NSString).substring(with: text.selectedRange())
        practice.selectionDidChange(hasText: text === link.textView ? selected.contains(Self.website) : !selected.isEmpty)
    }

    func textDidChange(_ notification: Notification) {
        practice.boxDidChange(to: box.textView.string)
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s2
        let width = min(440, bounds.width - 2 * HostStyle.Settings.Space.s6)
        let cardWidth = width - 2 * inset
        let cards = shownCards
        let heights = cards.map { $0.height(forWidth: cardWidth) }
        let height = heights.reduce(0, +) + CGFloat(cards.count + 1) * inset
        let x = pixelRounded((bounds.width - width) / 2), y = pixelRounded((bounds.height - height) / 2)
        glass.frame = NSRect(x: x, y: y, width: width, height: height)
        var top = y + inset
        for (card, height) in zip(cards, heights) {
            card.frame = NSRect(x: x + inset, y: top, width: cardWidth, height: height)
            top += height + inset
        }
        let size = hint.intrinsicContentSize
        hint.frame = NSRect(x: pixelRounded((bounds.width - size.width) / 2),
                            y: pixelRounded(bounds.height - HostStyle.Settings.Space.s5 - size.height),
                            width: size.width, height: size.height)
    }
}

private final class WelcomeGuidePracticeTextCard: HostView {
    let textView: NSTextView
    private let title: HostLabel

    init(title: String, text: String?) {
        self.title = HostLabel(title, style: HostStyle.Settings.Font.bodySmMedium, color: HostStyle.Chrome.secondary)
        textView = NSTextView()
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

    private func textHeight(forWidth width: CGFloat) -> CGFloat {
        let font = textView.font ?? HostStyle.Font.sheetTitle
        let two = 2 * ceil(font.boundingRectForFont.height)
        guard !textView.isEditable else { return two }
        let text = NSAttributedString(string: textView.string, attributes: [.font: font])
        let room = NSSize(width: max(1, width - 2 * HostStyle.Settings.Space.s4), height: .greatestFiniteMagnitude)
        return max(two, ceil(text.boundingRect(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading]).height))
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        3 * HostStyle.Settings.Space.s3 + title.intrinsicContentSize.height + textHeight(forWidth: width)
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s4
        let titleHeight = title.intrinsicContentSize.height
        title.frame = NSRect(x: inset, y: HostStyle.Settings.Space.s3, width: bounds.width - 2 * inset, height: titleHeight)
        textView.frame = NSRect(x: inset, y: title.frame.maxY + HostStyle.Settings.Space.s2, width: bounds.width - 2 * inset,
                                height: textHeight(forWidth: bounds.width))
    }
}
