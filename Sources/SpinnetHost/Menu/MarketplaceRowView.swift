import AppKit
import SpinnetCore

final class MarketplaceRowView: PluginLibraryLayout {
    private let line: PluginLibraryLine
    private let openDetails: (() -> Void)?
    private let detailButton: PluginLibraryButton?

    init(plugin: PublishedPlugin, state: PluginRepositoryModel.InstallState, isBusy: Bool,
         icon: MenuItemIcon? = nil, openDetails: (() -> Void)? = nil, install: @escaping () -> Void) {
        self.openDetails = openDetails
        let badge = MarketplacePluginBadge(title: plugin.releaseTitle, icon: icon, side: HostStyle.Settings.Control.sm)
        let labels = PluginLibraryStack()
        let title = HostLabel(plugin.releaseTitle, style: HostStyle.Settings.Font.bodyStrong)
        title.lineLimit = 1
        let metadata = HostLabel("\(plugin.version)  \(plugin.id.rawValue)", style: HostStyle.Settings.Font.bodySm,
                                 color: HostStyle.Chrome.secondary)
        metadata.lineLimit = 1
        metadata.truncationMode = .middle
        if case .failed(let message) = state {
            labels.setViews([title, HostLabel(message, style: HostStyle.Settings.Font.bodySm,
                                              color: HostStyle.Chrome.refusedText)], spacing: 2)
        } else {
            labels.setViews([title, metadata], spacing: 2)
        }
        let trailing = MarketplaceInstallControl.make(plugin: plugin, state: state, isBusy: isBusy, install: install)
        let details = openDetails.map { action in
            PluginLibraryButton(title: localized("\(plugin.releaseTitle) details"),
                                content: PluginLibraryFixedFrame(PluginLibraryGlyphView(.caretRight, size: 12,
                                                                                       color: HostStyle.Chrome.tertiary),
                                                                 width: 12, height: HostStyle.Settings.Control.sm),
                                action: action)
        }
        detailButton = details
        let content: [NSView] = [badge, labels, trailing]
        line = PluginLibraryLine(content + (details.map { [$0] } ?? []), spacing: HostStyle.Settings.Space.s3, flexible: 1)
        line.insets = NSEdgeInsets(top: HostStyle.Settings.Space.s2, left: HostStyle.Settings.Space.s4,
                                  bottom: HostStyle.Settings.Space.s2, right: HostStyle.Settings.Space.s4)
        line.minimumHeight = HostStyle.Settings.Control.lg
        super.init()
        group(plugin.releaseTitle)
        addSubview(line)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize { line.measure(width: width) }
    override func placeContent() { line.frame = bounds }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        guard openDetails != nil else { return hit }
        return hit is NSButton ? hit : self
    }

    override func mouseDown(with event: NSEvent) {
        if openDetails != nil { window?.makeFirstResponder(detailButton) }
        else { super.mouseDown(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)), let openDetails else {
            super.mouseUp(with: event)
            return
        }
        openDetails()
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
            let label = HostLabel.library(String(initials).uppercased(), size: side * 0.36, weight: .semibold,
                                          color: HostStyle.Chrome.secondary, lines: 1)
            label.accessibilityKind = .hidden
            artwork = label
        }
        super.init()
        addSubview(artwork)
        layer?.cornerRadius = side == HostStyle.Settings.Control.sm ? HostStyle.Settings.Radius.iconWell : HostStyle.Settings.Radius.md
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
                     prominent: Bool = false, install: @escaping () -> Void) -> NSView {
        switch state {
        case .installed:
            return SettingsStatusPill(text: localized("Installed"), tone: .good)
        case .downloading:
            return PluginLibraryLine([PluginLibraryProgressIndicator(label: localized("Installing \(plugin.releaseTitle)")),
                                      HostLabel(localized("Installing…"), style: HostStyle.Settings.Font.caption,
                                                color: .controlAccentColor)], spacing: HostStyle.Settings.Space.s1)
        case .awaitingReview:
            let pill = SettingsStatusPill(text: localized("Review"))
            pill.setAccessibilityLabel(localized("Waiting for review"))
            return pill
        case .available, .failed:
            let primary = prominent && state == .available
            let title = state == .available ? localized("Install") : localized("Retry")
            let color = primary ? NSColor.white : HostStyle.Chrome.label
            let label = HostLabel(title, style: HostStyle.Settings.Font.body, color: color)
            let content = PluginLibraryCapsule([label], padding: HostStyle.Settings.Space.s3,
                                               height: HostStyle.Settings.Control.sm,
                                               cornerRadius: HostStyle.Settings.Radius.sm)
            content.fill = { (primary ? .controlAccentColor : HostStyle.Chrome.glass(1), nil) }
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
        case .awaitingReview: return SettingsStatusPill(text: localized("Review"))
        case .available: return SettingsStatusPill(text: localized("Not installed"))
        case .failed: return SettingsStatusPill(text: localized("Installation failed"), tone: .failed)
        }
    }
}
