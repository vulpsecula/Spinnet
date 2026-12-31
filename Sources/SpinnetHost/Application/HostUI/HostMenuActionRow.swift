import AppKit

final class HostMenuActionRow: HostView, HostMenuHighlighting {
    enum Kind { case removal, disclosure }
    let kind: Kind
    private weak var item: NSMenuItem?
    private let background = HostView()
    private let icon = HostIconView(.trash2, size: NSMenuItem.iconSide)
    private let title: HostLabel
    var isHighlighted = false {
        didSet {
            if !isHighlighted { pointerFeedback?.pressed = false }
            if isHighlighted != oldValue { updateEnabledState() }
        }
    }

    init(item: NSMenuItem, kind: Kind) {
        self.kind = kind
        self.item = item
        title = HostLabel(item.title, style: HostStyle.Settings.Font.bodyRegular)
        super.init()
        title.lineLimit = 1
        title.accessibilityKind = .hidden
        background.layer?.cornerRadius = HostStyle.Settings.Radius.xs
        background.layer?.cornerCurve = .continuous
        [background, icon, title].forEach(addSubview)
        let feedback = answerPointer(.init(tint: .none, shape: .rounded(HostStyle.Settings.Radius.xs), motion: .still),
                                     tracksPointer: false)
        feedback.stateChanged = { [weak self] _ in self?.refreshLayerColors() }
        autoresizingMask = [.width]
        let text = title.intrinsicContentSize
        frame.size = NSSize(width: 2 * inset + iconWidth + gap + text.width, height: max(24, text.height + 6))
        setAccessibilityElement(true)
        setAccessibilityRole(.menuItem)
        setAccessibilityLabel(item.title)
        if kind == .disclosure { showDisclosure(expanded: false) }
        updateEnabledState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var inset: CGFloat { HostMenuRow.sideInset + HostStyle.Settings.Space.s2 }
    private var iconWidth: CGFloat { kind == .removal ? icon.size : PluginCardIconWell.side }
    private var gap: CGFloat { kind == .removal ? 6 : HostStyle.Settings.Space.s2 }

    func showDisclosure(expanded: Bool) {
        guard let item else { return }
        title.text = item.title
        icon.icon = expanded ? .chevronUp : .chevronDown
        setAccessibilityLabel(item.title)
        setAccessibilityExpanded(expanded)
    }

    func updateEnabledState() {
        let enabled = item?.isEnabled == true
        setAccessibilityEnabled(enabled)
        if kind == .removal {
            title.textColor = enabled ? HostStyle.Chrome.refusedText : .disabledControlTextColor
            icon.color = title.textColor
        } else {
            title.textColor = isHighlighted ? .alternateSelectedControlTextColor : .labelColor
            icon.color = isHighlighted ? .alternateSelectedControlTextColor : HostStyle.Chrome.secondary
        }
        refreshLayerColors()
    }

    override func updateLayerColors() {
        let pressed = pointerFeedback?.pressed == true
        if kind == .removal {
            background.layer?.backgroundColor = item?.isEnabled == true
                ? HostStyle.Chrome.removalFill(highlighted: isHighlighted, pressed: pressed)?.cgColor : nil
        } else {
            let fill = pressed ? HostStyle.accent.shadow(withLevel: 0.14) : HostStyle.accent
            background.layer?.backgroundColor = isHighlighted ? fill?.cgColor : nil
        }
    }

    override func layout() {
        super.layout()
        background.frame = bounds.insetForFrame(dx: HostMenuRow.sideInset, dy: 0)
        icon.frame = NSRect(x: inset, y: (bounds.height - icon.size) / 2, width: iconWidth, height: icon.size)
        let x = icon.frame.maxX + gap, height = title.intrinsicContentSize.height
        title.frame = NSRect(x: x, y: pixelRounded((bounds.height - height) / 2),
                             width: max(0, bounds.width - x - inset), height: height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func mouseDown(with event: NSEvent) {
        pointerFeedback?.pressed = item?.isEnabled == true
    }

    override func mouseUp(with event: NSEvent) {
        pointerFeedback?.pressed = false
        if bounds.contains(convert(event.locationInWindow, from: nil)) { _ = choose() }
    }

    override func accessibilityPerformPress() -> Bool { choose() }

    private func choose() -> Bool {
        guard let item, item.isEnabled, let menu = item.menu else { return false }
        if kind == .removal { menu.cancelTracking() }
        let index = menu.index(of: item)
        guard index >= 0 else { return false }
        menu.performActionForItem(at: index)
        return true
    }
}
