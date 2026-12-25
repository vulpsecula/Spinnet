import AppKit
import SpinnetCore

/// A Plugin in the Marketplace's list (DESIGN.md, Marketplace row): its icon,
/// its name over what it does, and its button. A click opens its details.
/// While the pointer is on one that Add to Menu adds, the stage shows where.
final class MarketplaceRowView: PluginLibraryLayout {
    struct Content: Equatable {
        let plugin: PublishedPlugin
        let state: PluginRepositoryModel.InstallState
        var icon: MenuItemIcon?
        /// One sentence; the version stands in until it is known.
        var explanation: String?
        /// An installed Plugin the edited Menu does not have yet.
        var canAdd = false
        /// It was installed here a moment ago.
        var isNew = false
        /// Its details were the last opened.
        var selected = false
    }

    struct Actions {
        var openDetails: (PublishedPlugin) -> Void = { _ in }
        var install: (PublishedPlugin) -> Void = { _ in }
        var add: (PluginID) -> Void = { _ in }
        var remove: ((PluginID) -> Void)?
        /// Shows on the stage where Add to Menu would put it; nil ends that.
        var preview: (PluginID?) -> Void = { _ in }
    }

    private(set) var content: Content
    var actions: Actions
    private let background = SettingsRoundedChrome(radius: HostStyle.Settings.Radius.md)
    private var badge = NSView()
    private let name = HostLabel(style: HostStyle.Settings.Font.bodyStrong)
    private let detail = HostLabel(style: HostStyle.Settings.Font.bodySm)
    private(set) var trailing = NSView()
    private lazy var detailButton = PluginLibraryButton(title: localized("\(content.plugin.releaseTitle) details"), content: NSView()) { [weak self] in
        self.map { $0.actions.openDetails($0.content.plugin) }
    }
    private var hovering = false

    init(_ content: Content, actions: Actions = .init()) {
        self.content = content
        self.actions = actions
        super.init()
        layer?.insertSublayer(background, at: 0)
        name.lineLimit = 1
        detail.lineLimit = 2
        for view in [detailButton, name, detail] as [NSView] { addSubview(view) }
        show()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// Shows a new state in place, so the pointer stays on its row.
    func update(_ content: Content, actions: Actions) {
        self.actions = actions
        guard content != self.content else { return }
        let couldAdd = self.content.canAdd
        self.content = content
        show()
        if hovering, couldAdd != content.canAdd { actions.preview(content.canAdd ? content.plugin.id : nil) }
    }

    private func show() {
        let plugin = content.plugin
        group(plugin.releaseTitle)
        name.text = plugin.releaseTitle
        if case .failed(let message) = content.state {
            detail.text = message
            detail.textColor = HostStyle.Chrome.refusedText
        } else {
            detail.text = content.explanation ?? plugin.version
            detail.textColor = HostStyle.Chrome.secondary
        }
        toolTip = detail.text
        badge.removeFromSuperview()
        badge = MarketplacePluginBadge(title: plugin.releaseTitle, icon: content.icon, side: HostStyle.Settings.Control.sm)
        trailing.removeFromSuperview()
        trailing = content.canAdd
            ? MarketplaceInstallControl.button(localized("Add to Menu"), label: localized("Add \(plugin.releaseTitle) to the Menu"),
                                               prominent: content.isNew) { [weak self] in self?.actions.add(plugin.id) }
            : MarketplaceInstallControl.make(plugin: plugin, state: content.state, remove: actions.remove.map { _ in
                { [weak self] in self?.actions.remove?(plugin.id) }
            }) { [weak self] in self?.actions.install(plugin) }
        addSubview(badge)
        addSubview(trailing)
        refreshLayerColors()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private static let gap = HostStyle.Settings.Space.s3
    private static let padding = HostStyle.Settings.Space.s3

    private func textWidth(_ width: CGFloat) -> CGFloat {
        max(1, width - 2 * Self.padding - HostStyle.Settings.Control.sm - 2 * Self.gap - trailing.librarySize().width)
    }

    override func measure(width: CGFloat) -> NSSize {
        let width = width.isFinite ? width : HostStyle.Settings.sideColumnWidth
        let text = name.librarySize().height + detail.librarySize(width: textWidth(width)).height
        return NSSize(width: width, height: max(HostStyle.Settings.marketplaceRowHeight, text + 2 * HostStyle.Settings.Space.s2))
    }

    override func placeContent() {
        withoutLayerActions { background.resize(to: bounds) }
        detailButton.frame = bounds
        let side = HostStyle.Settings.Control.sm, control = trailing.librarySize(), width = textWidth(bounds.width)
        place(badge, x: Self.padding, y: (bounds.height - side) / 2, width: side, height: side)
        place(trailing, x: bounds.width - Self.padding - control.width, y: (bounds.height - control.height) / 2,
              width: control.width, height: control.height)
        let title = name.librarySize(width: width).height, text = detail.librarySize(width: width).height
        let x = Self.padding + side + Self.gap, top = (bounds.height - title - text) / 2
        place(name, x: x, y: top, width: width, height: title)
        place(detail, x: x, y: top + title, width: width, height: text)
    }

    override func updateLayerColors() {
        withoutLayerActions {
            background.setFill(hovering && content.canAdd ? .controlAccentColor.withAlphaComponent(0.1)
                : hovering || content.selected ? HostStyle.Settings.fill : .clear)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSButton ? hit : detailButton
    }

    // MARK: Pointer

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        trackPointer()
        // A row taken out and put back keeps its look only under the pointer.
        if window == nil { pointerMoved(inside: false) }
    }

    override func mouseEntered(with event: NSEvent) { pointerMoved(inside: true) }
    override func mouseExited(with event: NSEvent) { pointerMoved(inside: false) }

    func pointerMoved(inside: Bool) {
        guard hovering != inside else { return }
        hovering = inside
        refreshLayerColors()
        if content.canAdd { actions.preview(inside ? content.plugin.id : nil) }
    }
}

final class MarketplacePluginBadge: PluginLibraryLayout {
    private let artwork: NSView
    private let side: CGFloat

    init(title: String, icon: MenuItemIcon?, side: CGFloat) {
        self.side = side
        if let icon {
            artwork = MenuItemIconImageView(icon: icon, side: side, symbolPointSize: side * 0.6, tint: .controlAccentColor)
        } else {
            let initials = title.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
            let label = HostLabel.library(String(initials).uppercased(), size: side == HostStyle.Settings.Control.sm ? 11 : 22, weight: .semibold,
                                          color: HostStyle.Chrome.secondary, lines: 1)
            label.accessibilityKind = .hidden
            artwork = label
        }
        super.init()
        addSubview(artwork)
        layer?.cornerRadius = side == HostStyle.Settings.Control.sm ? HostStyle.Settings.Radius.iconWell : HostStyle.Settings.Radius.lg
        layer?.cornerCurve = .continuous
        if icon?.picture?.isTemplate != false { refreshLayerColors() }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize { NSSize(width: side, height: side) }

    override func placeContent() {
        let size = artwork.librarySize()
        place(artwork, x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    override func updateLayerColors() {
        let picture = (artwork as? MenuItemIconImageView)?.icon.picture
        layer?.backgroundColor = picture?.isTemplate == false ? nil : HostStyle.Settings.fill.cgColor
    }
}

enum MarketplaceInstallControl {
    static func make(plugin: PublishedPlugin, state: PluginRepositoryModel.InstallState,
                     prominent: Bool = false, remove: (() -> Void)? = nil, install: @escaping () -> Void) -> NSView {
        switch state {
        case .installed:
            let pill = SettingsStatusPill(text: localized("Installed"), tone: .good, opensMenu: remove != nil)
            guard let remove else { return pill }
            let button = PluginLibraryButton(title: localized("Installed"), content: pill)
            button.menuItems = { [HostMenuItem(localized("Remove"), icon: .trash, action: remove)] }
            button.setAccessibilityHelp(localized("More Actions for \(plugin.releaseTitle)"))
            return button
        case .waiting:
            let pill = SettingsStatusPill(text: localized("Waiting"), tone: .neutral)
            pill.setAccessibilityLabel(localized("\(plugin.releaseTitle) installs next"))
            return pill
        case .downloading:
            return PluginLibraryLine([PluginLibraryProgressIndicator(label: localized("Installing \(plugin.releaseTitle)")),
                                      HostLabel(localized("Installing…"), style: HostStyle.Settings.Font.bodySmMedium,
                                                color: .controlAccentColor)], spacing: HostStyle.Settings.Space.s1)
        case .awaitingReview:
            let pill = SettingsStatusPill(text: localized("Review"), tone: .ongoing)
            pill.setAccessibilityLabel(localized("Waiting for review"))
            return pill
        case .available, .failed:
            return button(state == .available ? localized("Install") : localized("Retry"),
                          label: localized("Install \(plugin.releaseTitle)"), prominent: prominent && state == .available, action: install)
        }
    }

    /// Filled with the accent when `prominent`; VoiceOver says `label`, else
    /// the title.
    static func button(_ title: String, label: String? = nil, prominent: Bool = false, action: @escaping () -> Void) -> PluginLibraryButton {
        let text = HostLabel(title, style: HostStyle.Settings.Font.bodyStrong, color: prominent ? .white : HostStyle.Chrome.label)
        let content = PluginLibraryCapsule([text], padding: HostStyle.Settings.Space.s3,
                                           height: HostStyle.Settings.Control.sm, cornerRadius: HostStyle.Settings.Radius.sm)
        content.fill = {
            let accent = HostStyle.accentGradient
            return prominent ? (accent.top, accent.bottom) : HostStyle.Settings.buttonGlass
        }
        content.border = { prominent ? .clear : HostStyle.Settings.cardLine }
        return PluginLibraryButton(title: label ?? title, content: content, action: action)
    }
}
