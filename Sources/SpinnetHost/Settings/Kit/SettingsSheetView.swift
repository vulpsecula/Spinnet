import AppKit

/// A sheet's header: the Plugin's icon, what the sheet is about and one line
/// under it, with an optional control at the trailing edge.
final class SettingsSheetHeaderView: PrivacyLayoutView {
    static let badgeSide = HostStyle.Settings.Control.lg

    let title: HostLabel
    private let subtitle = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let badge: NSView?
    private let accessory: NSView?

    init(badge: NSView? = nil, title: String, subtitle: String? = nil, accessory: NSView? = nil) {
        self.title = HostLabel(title, style: HostStyle.Settings.Font.pageTitle)
        self.badge = badge
        self.accessory = accessory
        super.init()
        self.title.accessibilityKind = .heading
        for view in [badge, self.title, self.subtitle, accessory].compactMap({ $0 }) { addSubview(view) }
        setAccessibilityElement(false)
        update(subtitle: subtitle)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    static func badge(_ icon: MenuItemIcon?) -> PluginBadgeView {
        PluginBadgeView(side: badgeSide, cornerRadius: HostStyle.Settings.Radius.md, icon: icon)
    }

    func update(subtitle text: String?) {
        subtitle.text = text ?? ""
        subtitle.isHidden = subtitle.text.isEmpty
        invalidatePrivacyLayout()
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s1
        let gap = HostStyle.Settings.Space.s3
        let side = badge?.intrinsicContentSize ?? .zero
        let tail = accessory?.intrinsicContentSize ?? .zero
        let x = inset + (badge == nil ? 0 : side.width + gap)
        let textWidth = max(1, width - x - inset - (accessory == nil ? 0 : tail.width + gap))
        let titleHeight = title.size(forWidth: textWidth).height
        let subtitleHeight = subtitle.isHidden ? 0 : subtitle.size(forWidth: textWidth).height + HostStyle.Settings.subtitleGap
        let height = max(side.height, titleHeight + subtitleHeight, tail.height)
        let y = (height - titleHeight - subtitleHeight) / 2
        if let badge { place(badge, x: inset, y: (height - side.height) / 2, width: side.width, height: side.height, placing: placing) }
        place(title, x: x, y: y, width: textWidth, height: titleHeight, placing: placing)
        if !subtitle.isHidden {
            place(subtitle, x: x, y: y + titleHeight + HostStyle.Settings.subtitleGap, width: textWidth,
                  height: subtitleHeight - HostStyle.Settings.subtitleGap, placing: placing)
        }
        if let accessory {
            place(accessory, x: width - tail.width, y: (height - tail.height) / 2, width: tail.width, height: tail.height, placing: placing)
        }
        return height
    }
}

/// A sheet's foot: links at the leading edge, buttons at the trailing one.
final class SettingsSheetFootView: PrivacyLayoutView {
    private let links: [NSView]
    private let buttons: [NSView]

    init(links: [NSView] = [], buttons: [NSView]) {
        self.links = links
        self.buttons = buttons
        super.init()
        (links + buttons).forEach(addSubview)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let height = (links + buttons).map(\.intrinsicContentSize.height).max() ?? 0
        var x = HostStyle.Settings.Space.s1
        for view in links where !view.isHidden {
            let size = view.intrinsicContentSize
            place(view, x: x, y: (height - size.height) / 2, width: size.width, height: size.height, placing: placing)
            // A link and the amount it clears read as one.
            x += size.width + (view is HostLabel || !(links.next(after: view) is HostLabel) ? HostStyle.Settings.Space.s4 : HostStyle.Settings.Space.s2)
        }
        x = width
        for view in buttons.reversed() where !view.isHidden {
            let size = view.intrinsicContentSize
            x -= size.width
            place(view, x: x, y: (height - size.height) / 2, width: size.width, height: size.height, placing: placing)
            x -= HostStyle.Settings.Space.s2
        }
        return height
    }
}

private extension Array where Element == NSView {
    func next(after view: NSView) -> NSView? {
        guard let index = firstIndex(where: { $0 === view }), index + 1 < count else { return nil }
        return self[index + 1]
    }
}

/// The content of a Settings sheet: header, content that scrolls once the
/// sheet is as tall as it may be, and foot, 20 in and 16 apart. The sheet is
/// as tall as its content and grows downwards as that changes.
final class SettingsSheetView: PrivacyLayoutView {
    static let width: CGFloat = 440
    static let maximumHeight: CGFloat = 640

    private let sheetWidth: CGFloat
    private let header: PrivacyLayoutView
    private let content: PrivacyVerticalLayout
    private let foot: SettingsSheetFootView
    private let scroll = HostScrollView()
    private let document = HostView()
    /// The height the content keeps at least, at a width: that of a part
    /// not shown now, so the sheet stays put as the user changes parts.
    var contentFloor: (CGFloat) -> CGFloat = { _ in 0 }
    /// Sees a key before the controls, as ⌘Z for the whole sheet.
    var onKeyEquivalent: ((NSEvent) -> Bool)?

    init(width: CGFloat = SettingsSheetView.width, header: PrivacyLayoutView, content: PrivacyVerticalLayout,
         foot: SettingsSheetFootView) {
        sheetWidth = width
        self.header = header
        self.content = content
        self.foot = foot
        super.init()
        document.addSubview(content)
        document.setAccessibilityElement(false)
        scroll.drawsBackground = false
        scroll.installHostScroller()
        scroll.documentView = document
        // Cards draw their hairline on their own edge.
        for view in [header, scroll, foot] as [NSView] { addSubview(view) }
        frame.size = intrinsicContentSize
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: sheetWidth, height: ceil(arrange(width: sheetWidth, placing: false)))
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s5
        let gap = HostStyle.Settings.Space.s4
        let inner = width - 2 * inset
        let headerHeight = header.contentHeight(forWidth: inner)
        let footHeight = foot.contentHeight(forWidth: inner)
        let contentHeight = content.contentHeight(forWidth: inner)
        let fixed = 2 * inset + headerHeight + footHeight + 2 * gap
        let shown = max(0, min(max(contentHeight, contentFloor(inner)), Self.maximumHeight - fixed))
        place(header, x: inset, y: inset, width: inner, height: headerHeight, placing: placing)
        if placing {
            // The scroll bar stays in the sheet's margin.
            scroll.frame = NSRect(x: inset, y: inset + headerHeight + gap, width: inner + HostStyle.Settings.Space.s3, height: shown)
            document.setFrameSize(NSSize(width: inner, height: contentHeight))
            content.frame = document.bounds
        }
        place(foot, x: inset, y: inset + headerHeight + gap + shown + gap, width: inner, height: footHeight, placing: placing)
        return fixed + shown
    }

    override func invalidatePrivacyLayout() {
        super.invalidatePrivacyLayout()
        needsLayout = true
        fitWindow()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKeyEquivalent?(event) == true || super.performKeyEquivalent(with: event)
    }

    func scrollToTop() {
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        fitWindow()
    }

    /// Keeps the sheet's top edge where it is.
    private func fitWindow() {
        guard let window, window.contentView === self else { return }
        let size = window.frameRect(forContentRect: NSRect(origin: .zero, size: intrinsicContentSize)).size
        guard abs(size.height - window.frame.height) > 0.5 else { return }
        var frame = window.frame
        frame.origin.y = frame.maxY - size.height
        frame.size = size
        window.setFrame(frame, display: true)
    }
}
