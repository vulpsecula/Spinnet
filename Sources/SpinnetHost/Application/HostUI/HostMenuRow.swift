import AppKit

/// A menu whose rows may be `HostMenuRow`s: it tells them when they are
/// highlighted, and its owner when it opens and closes.
class HostRowMenu: NSMenu, NSMenuDelegate {
    var onOpen: () -> Void = {}
    var onClose: () -> Void = {}

    init() {
        super.init(title: "")
        autoenablesItems = false
        delegate = self
    }

    required init(coder: NSCoder) { fatalError("Not supported") }

    func menuWillOpen(_ menu: NSMenu) { onOpen() }
    func menuDidClose(_ menu: NSMenu) {
        items.forEach { ($0.view as? HostMenuRow)?.isHighlighted = false }
        onClose()
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        for other in items { (other.view as? HostMenuRow)?.isHighlighted = other === item && other.isEnabled }
    }

    /// A date or group name above the rows it covers.
    func addHeader(_ title: String) {
        if #available(macOS 14.0, *) {
            addItem(.sectionHeader(title: title))
        } else {
            let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            addItem(header)
        }
    }

    /// Adds a two-line row. A click on it, or Return, runs `perform`; its
    /// button, if any, runs its own action. Both close the menu first.
    func addRow(_ content: HostMenuRow.Content, perform: (() -> Void)?) {
        let item: NSMenuItem = perform.map { HostMenuItem(content.title, action: $0) }
            ?? NSMenuItem(title: content.title, action: nil, keyEquivalent: "")
        item.isEnabled = perform != nil
        item.setAccessibilityLabel(content.spokenText)
        item.view = HostMenuRow(content)
        addItem(item)
    }
}

/// DESIGN.md, Menus with a second level: a row that carries what a Plugin
/// card carries: its icon, its name, one line of news with an optional
/// status dot, and at the end a time, a lock or the one button it needs.
final class HostMenuRow: HostView {
    struct Content {
        enum Trailing {
            case none
            case text(String)
            case lock
            case button(title: String, label: String, action: () -> Void)
        }

        var icon: MenuItemIcon?
        var title: String
        var news: String
        var dot: NSColor?
        var help: String?
        var trailing = Trailing.none
        /// Whether a click beside the button does what the row does. A row
        /// whose only action is its button leaves this off, so a stray
        /// click changes nothing.
        var opensOnClick = true

        var spokenText: String {
            guard case .text(let text) = trailing else { return [title, news].joined(separator: ", ") }
            return [title, news, text].joined(separator: ", ")
        }
    }

    static let height: CGFloat = 40
    /// AppKit draws its own rows this far in from the menu's edges.
    static let sideInset: CGFloat = 5
    static let padding: CGFloat = 9
    static let badgeSide: CGFloat = 24
    static let minimumWidth: CGFloat = 256
    static let maximumWidth: CGFloat = 340

    let content: Content
    var isHighlighted = false { didSet { if isHighlighted != oldValue { showHighlight() } } }

    private let highlight = HostView()
    private let badge: PluginBadgeView
    private let title: HostLabel
    private let news: HostLabel
    private let dot = HostView()
    private let time = HostLabel(style: HostStyle.Settings.Font.caption, color: HostStyle.Chrome.secondary)
    private let lock = HostIconView(.lockSimple, size: 12, color: HostStyle.Chrome.secondary)
    private(set) var button: HostCapsuleButton?

    init(_ content: Content) {
        self.content = content
        badge = PluginBadgeView(side: Self.badgeSide, icon: content.icon)
        title = HostLabel(content.title, style: HostStyle.Settings.Font.body)
        news = HostLabel(content.news, style: HostTextStyle(size: 11, monospacedDigit: true), color: HostStyle.Chrome.secondary)
        super.init()
        for label in [title, news, time] {
            label.lineLimit = 1
            label.accessibilityKind = .hidden
        }
        toolTip = content.help
        setAccessibilityElement(true)
        setAccessibilityRole(.menuItem)
        setAccessibilityLabel(content.spokenText)
        setAccessibilityHelp(content.help)
        highlight.layer?.cornerRadius = HostStyle.Settings.Radius.xs
        highlight.isHidden = true
        dot.layer?.cornerRadius = 3
        dot.isHidden = content.dot == nil
        lock.isHidden = true
        time.isHidden = true
        for view in [highlight, badge, title, dot, news, time, lock] as [NSView] { addSubview(view) }
        switch content.trailing {
        case .none: break
        case .text(let text):
            time.text = text
            time.isHidden = false
        case .lock: lock.isHidden = false
        case .button(let title, let label, let action):
            let button = HostCapsuleButton(title: title, height: 24) { [weak self] in
                self?.enclosingMenuItem?.menu?.cancelTracking()
                action()
            }
            button.textStyle = HostStyle.Settings.Font.bodySmStrong
            button.cornerRadius = HostStyle.Settings.Radius.xs
            button.accessibleName = label
            addSubview(button)
            self.button = button
        }
        autoresizingMask = [.width]
        frame.size = NSSize(width: fittingWidth, height: Self.height)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: fittingWidth, height: Self.height) }

    private var fittingWidth: CGFloat {
        let text = max(title.intrinsicContentSize.width, news.intrinsicContentSize.width + dotSpace)
        let tail = trailingWidth
        let width = 2 * (Self.sideInset + Self.padding) + Self.badgeSide + HostStyle.Settings.Space.s2 + text
            + (tail > 0 ? HostStyle.Settings.Space.s4 + tail : 0)
        return min(Self.maximumWidth, max(Self.minimumWidth, ceil(width)))
    }

    private var dotSpace: CGFloat { dot.isHidden ? 0 : 6 + HostStyle.Settings.glyphGap }

    private var trailingWidth: CGFloat {
        if let button { return button.intrinsicContentSize.width }
        if !time.isHidden { return time.intrinsicContentSize.width }
        return lock.isHidden ? 0 : lock.size
    }

    private func showHighlight() {
        highlight.isHidden = !isHighlighted
        let onAccent = NSColor.alternateSelectedControlTextColor
        title.textColor = isHighlighted ? onAccent : .labelColor
        for label in [news, time] { label.textColor = isHighlighted ? onAccent : HostStyle.Chrome.secondary }
        lock.color = isHighlighted ? onAccent : HostStyle.Chrome.secondary
        badge.isHighlighted = isHighlighted
        refreshLayerColors()
    }

    override func updateLayerColors() {
        highlight.layer?.backgroundColor = HostStyle.accent.cgColor
        dot.layer?.backgroundColor = content.dot?.cgColor
    }

    override func layout() {
        super.layout()
        highlight.frame = bounds.insetBy(dx: Self.sideInset, dy: 0)
        let start = Self.sideInset + Self.padding
        let end = bounds.width - start
        badge.frame = NSRect(x: start, y: (bounds.height - Self.badgeSide) / 2, width: Self.badgeSide, height: Self.badgeSide)
        let tail = trailingWidth
        if let button {
            let height = button.intrinsicContentSize.height
            button.frame = NSRect(x: end - tail, y: (bounds.height - height) / 2, width: tail, height: height)
        }
        let timeHeight = time.intrinsicContentSize.height
        time.frame = NSRect(x: end - tail, y: pixelRounded((bounds.height - timeHeight) / 2), width: tail, height: timeHeight)
        lock.frame = NSRect(x: end - lock.size, y: (bounds.height - lock.size) / 2, width: lock.size, height: lock.size)
        let textX = badge.frame.maxX + HostStyle.Settings.Space.s2
        let width = max(0, end - (tail > 0 ? tail + HostStyle.Settings.Space.s2 : 0) - textX)
        let titleHeight = title.intrinsicContentSize.height, newsHeight = news.intrinsicContentSize.height
        let top = pixelRounded((bounds.height - titleHeight - newsHeight) / 2)
        title.frame = NSRect(x: textX, y: top, width: width, height: titleHeight)
        dot.frame = NSRect(x: textX, y: title.frame.maxY + pixelRounded((newsHeight - 6) / 2), width: 6, height: 6)
        news.frame = NSRect(x: textX + dotSpace, y: title.frame.maxY, width: max(0, width - dotSpace), height: newsHeight)
    }

    override func mouseUp(with event: NSEvent) {
        guard content.opensOnClick, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        _ = choose()
    }

    override func accessibilityPerformPress() -> Bool { choose() }
    override func accessibilityChildren() -> [Any]? { button.map { [$0] } ?? [] }

    /// Runs the row's own action, as Return on the highlighted row does.
    private func choose() -> Bool {
        guard let item = enclosingMenuItem, item.isEnabled, let menu = item.menu else { return false }
        menu.cancelTracking()
        menu.performActionForItem(at: menu.index(of: item))
        return true
    }
}

extension NSMenuItem {
    /// Shows `text` or a status dot at the end of a native row, in line with
    /// the shortcuts and arrows of the rows beside it, whose titles are
    /// `siblings`.
    /// AppKit copies an attributed title into `title`, so the plain one is
    /// passed in.
    func setTrailing(_ text: String? = nil, dot: NSColor? = nil, of title: String, besides siblings: [String],
                     label: String? = nil) {
        let font = NSFont.menuFont(ofSize: 0)
        func width(_ string: String) -> CGFloat { ceil((string as NSString).size(withAttributes: [.font: font]).width) }
        let tail = text.map(width) ?? 6
        let edge = max(siblings.map(width).max() ?? 0, width(title) + HostStyle.Settings.Space.s4 + tail)
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: edge)]
        let line = NSMutableAttributedString(string: title + "\t" + (text ?? ""), attributes: [.font: font, .paragraphStyle: paragraph])
        if let dot {
            let image = NSImage(size: NSSize(width: 6, height: 6), flipped: false) { rect in
                dot.setFill()
                NSBezierPath(ovalIn: rect).fill()
                return true
            }
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = NSRect(x: 0, y: (font.capHeight - 6) / 2, width: 6, height: 6)
            line.append(NSAttributedString(attachment: attachment))
            line.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: line.length))
        }
        attributedTitle = line
        setAccessibilityLabel([title, label ?? text].compactMap { $0 }.joined(separator: ", "))
    }
}
