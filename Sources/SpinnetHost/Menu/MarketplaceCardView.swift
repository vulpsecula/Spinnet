import AppKit
import SpinnetCore

final class MarketplaceCardView: PluginLibraryLayout {
    private let card = SettingsCardView()
    private let badge: MarketplacePluginBadge
    private let name: HostLabel
    private let metadata: NSView
    private let trailing: NSView
    private let detailButton: PluginLibraryButton?

    init(plugin: PublishedPlugin, state: PluginRepositoryModel.InstallState, isBusy: Bool,
         icon: MenuItemIcon? = nil, selected: Bool = false, openDetails: (() -> Void)? = nil,
         remove: (() -> Void)? = nil, install: @escaping () -> Void) {
        badge = MarketplacePluginBadge(title: plugin.releaseTitle, icon: icon, side: HostStyle.Settings.Control.sm)
        name = HostLabel(plugin.releaseTitle, style: HostStyle.Settings.Font.bodyStrong)
        name.lineLimit = 1
        if case .failed(let message) = state {
            let failure = HostLabel(message, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refusedText)
            failure.lineLimit = 1
            failure.toolTip = message
            metadata = failure
        } else {
            let version = HostLabel(plugin.version, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
            let identifier = HostLabel(plugin.id.rawValue, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
            identifier.lineLimit = 1
            metadata = PluginLibraryLine([version, identifier], spacing: HostStyle.Settings.Space.s2, flexible: 1)
        }
        trailing = MarketplaceInstallControl.make(plugin: plugin, state: state, isBusy: isBusy,
                                                   prominent: false, remove: remove, install: install)
        detailButton = openDetails.map { action in
            PluginLibraryButton(title: localized("\(plugin.releaseTitle) details"), content: NSView(), action: action)
        }
        super.init()
        group(plugin.releaseTitle)
        addSubview(card)
        if let detailButton { addSubview(detailButton) }
        for view in [badge, name, metadata, trailing] { addSubview(view) }
        if selected {
            layer?.cornerRadius = HostStyle.Settings.Radius.md
            layer?.borderWidth = HostStyle.Settings.selectedCardRing
            refreshLayerColors()
        }
        toolTip = plugin.releaseTitle
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var titleHeight: CGFloat { max(18, name.intrinsicContentSize.height) }
    private var stateHeight: CGFloat { max(HostStyle.Settings.Control.sm, trailing.librarySize().height) }

    override func measure(width: CGFloat) -> NSSize {
        let size = HostStyle.Settings.pluginCard
        let contentHeight = 2 * HostStyle.Settings.Space.s3 + stateHeight + HostStyle.Settings.Space.s2
            + titleHeight + 2 + metadata.librarySize(width: width).height
        return NSSize(width: width.isFinite ? width : size.width, height: max(contentHeight, size.height))
    }

    override func placeContent() {
        card.frame = bounds
        detailButton?.frame = bounds
        let inset = HostStyle.Settings.Space.s3
        let side = HostStyle.Settings.Control.sm
        let width = bounds.width - 2 * inset
        let state = trailing.librarySize(width: max(0, width - side - HostStyle.Settings.Space.s2))
        place(badge, x: inset, y: inset, width: side, height: side)
        place(trailing, x: bounds.width - inset - state.width, y: inset + (stateHeight - state.height) / 2,
              width: state.width, height: state.height)
        let titleTop = inset + stateHeight + HostStyle.Settings.Space.s2
        place(name, x: inset, y: titleTop, width: width, height: titleHeight)
        let dataTop = titleTop + titleHeight + 2
        place(metadata, x: inset, y: dataTop, width: width, height: metadata.librarySize(width: width).height)
    }

    override func updateLayerColors() {
        layer?.borderColor = NSColor.controlAccentColor.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if hit is NSButton { return hit }
        return detailButton ?? hit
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
    static func make(plugin: PublishedPlugin, state: PluginRepositoryModel.InstallState, isBusy: Bool,
                     prominent: Bool = false, remove: (() -> Void)? = nil, install: @escaping () -> Void) -> NSView {
        switch state {
        case .installed:
            let pill = SettingsStatusPill(text: localized("Installed"), tone: .good, opensMenu: remove != nil)
            guard let remove else { return pill }
            let button = PluginLibraryButton(title: localized("Installed"), content: pill)
            button.menuItems = { [HostMenuItem(localized("Remove…"), action: remove)] }
            button.setAccessibilityHelp(localized("More Actions for \(plugin.releaseTitle)"))
            return button
        case .downloading:
            return PluginLibraryLine([PluginLibraryProgressIndicator(label: localized("Installing \(plugin.releaseTitle)")),
                                      HostLabel(localized("Installing…"), style: HostStyle.Settings.Font.bodySmMedium,
                                                color: .controlAccentColor)], spacing: HostStyle.Settings.Space.s1)
        case .awaitingReview:
            let pill = SettingsStatusPill(text: localized("Review"), tone: .ongoing)
            pill.setAccessibilityLabel(localized("Waiting for review"))
            return pill
        case .available, .failed:
            let primary = prominent && state == .available
            let title = state == .available ? localized("Install") : localized("Retry")
            let color = primary ? NSColor.white : HostStyle.Chrome.label
            let label = HostLabel(title, style: HostStyle.Settings.Font.bodyStrong, color: color)
            let content = PluginLibraryCapsule([label], padding: HostStyle.Settings.Space.s3,
                                               height: HostStyle.Settings.Control.sm,
                                               cornerRadius: HostStyle.Settings.Radius.sm)
            content.fill = {
                let accent = HostStyle.accentGradient
                return primary ? (accent.top, accent.bottom) : HostStyle.Settings.buttonGlass
            }
            content.border = { primary ? .clear : HostStyle.Settings.cardLine }
            let button = PluginLibraryButton(title: localized("Install \(plugin.releaseTitle)"), content: content, action: install)
            button.isEnabled = !isBusy
            content.alphaValue = isBusy ? 0.45 : 1
            return button
        }
    }

    static func status(_ state: PluginRepositoryModel.InstallState) -> SettingsStatusPill {
        switch state {
        case .installed: return SettingsStatusPill(text: localized("Installed"), tone: .good)
        case .downloading: return SettingsStatusPill(text: localized("Installing…"))
        case .awaitingReview: return SettingsStatusPill(text: localized("Review"), tone: .ongoing)
        case .available: return SettingsStatusPill(text: localized("Not installed"))
        case .failed: return SettingsStatusPill(text: localized("Installation failed"), tone: .failed)
        }
    }
}
