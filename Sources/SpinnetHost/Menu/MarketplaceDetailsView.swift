import AppKit
import SpinnetCore

final class MarketplaceDetailsView: PluginLibraryLayout {
    private let scroll = PluginLibraryScrollView()

    init(plugin: PublishedPlugin, repository: PluginUpdateSource, state: PluginRepositoryModel.InstallState,
         isBusy: Bool, icon: MenuItemIcon?, install: @escaping () -> Void) {
        super.init()
        group(localized("\(plugin.releaseTitle) in the Marketplace"))
        addSubview(scroll)

        let badge = MarketplacePluginBadge(title: plugin.releaseTitle, icon: icon, side: 48)
        let name = HostLabel(plugin.releaseTitle, style: HostStyle.Settings.Font.pageTitle)
        name.lineLimit = 1
        name.accessibilityKind = .heading
        let identifier = HostLabel(plugin.id.rawValue, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        identifier.lineLimit = 1
        identifier.truncationMode = .middle
        let labels = PluginLibraryStack()
        labels.setViews([name, identifier], spacing: 2)
        let action = MarketplaceInstallControl.make(plugin: plugin, state: state, isBusy: isBusy, prominent: true, install: install)
        let header = PluginLibraryLine([badge, labels, action], spacing: HostStyle.Settings.Space.s3, flexible: 1)
        let status = PluginLibraryLine([SettingsStatusPill(text: localized("Version \(plugin.version)")),
                                      MarketplaceInstallControl.status(state)], spacing: HostStyle.Settings.Space.s2)
        var contents: [PluginLibraryStack.Item] = [.init(header, after: HostStyle.Settings.Space.s3),
                                                  .init(status, after: HostStyle.Settings.Space.s4)]
        if case .failed(let message) = state {
            contents.append(.init(HostLabel(message, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refused),
                                  after: HostStyle.Settings.Space.s4))
        }
        if plugin.releaseNotes != nil || plugin.releaseURL != nil {
            let notes = PluginLibraryStack()
            let padding = HostStyle.Settings.Space.s3
            notes.insets = NSEdgeInsets(top: padding, left: padding, bottom: padding, right: padding)
            var views: [NSView] = []
            if let body = plugin.releaseNotes { views.append(HostLabel(body, style: HostStyle.Settings.Font.bodySm)) }
            if let url = plugin.releaseURL {
                views.append(SettingsTextLinkButton(title: localized("View Release on GitHub")) { NSWorkspace.shared.open(url) })
            }
            notes.setViews(views, spacing: HostStyle.Settings.Space.s2)
            contents.append(.init(PluginLibrarySectionView(title: localized("Release notes"), count: nil,
                                                           content: SettingsGroupedRowsView([notes])),
                                  after: HostStyle.Settings.Space.s5))
        }
        var release: [NSView] = []
        if let publishedAt = plugin.publishedAt {
            let date = publishedAt.formatted(.dateTime.day().month(.wide).year().locale(HostLocalization.locale))
            release.append(Self.releaseRow(localized("Released"), value: date))
        }
        release.append(Self.releaseRow(localized("Repository"), value: repository.github))
        contents.append(.init(PluginLibrarySectionView(title: localized("Release"), count: nil,
                                                       content: SettingsGroupedRowsView(release))))
        scroll.list.items = contents
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize { scroll.list.measure(width: width) }

    override func placeContent() {
        scroll.frame = bounds
        scroll.layoutList()
    }

    private static func releaseRow(_ title: String, value: String) -> PluginLibraryLine {
        let label = HostLabel(title, style: HostStyle.Settings.Font.body)
        let data = HostLabel(value, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        data.alignment = .right
        let row = PluginLibraryLine([label, data], spacing: HostStyle.Settings.Space.s2, flexible: 1)
        row.minimumHeight = HostStyle.Settings.Control.lg
        row.insets = NSEdgeInsets(top: HostStyle.Settings.Space.s2, left: HostStyle.Settings.Space.s4,
                                  bottom: HostStyle.Settings.Space.s2, right: HostStyle.Settings.Space.s4)
        return row
    }
}

final class MarketplaceNavigationView: PluginLibraryLayout {
    let back: PluginLibraryButton
    let forward: PluginLibraryButton
    private let divider = SettingsRowDividerView()
    private let capsule = SettingsCapsuleLayer()
    private let listTitle = HostLabel(localized("All Plugins"), style: HostStyle.Settings.Font.body)
    private let buttonWidth = HostStyle.Settings.navigationButtonWidth

    init(back: @escaping () -> Void, forward: @escaping () -> Void) {
        self.back = Self.button(.caretLeft, title: localized("Back to All Plugins"), action: back)
        self.forward = Self.button(.caretRight, title: localized("Forward"), action: forward)
        super.init()
        layer?.addSublayer(capsule)
        for view in [self.back, self.forward, divider, listTitle] as [NSView] { addSubview(view) }
        group(localized("Back and Forward"))
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(showingDetails: Bool, canGoForward: Bool) {
        back.isEnabled = showingDetails
        back.content.alphaValue = showingDetails ? 1 : 0.45
        forward.isEnabled = canGoForward
        forward.content.alphaValue = canGoForward ? 1 : 0.45
    }

    override func measure(width: CGFloat) -> NSSize {
        NSSize(width: 2 * buttonWidth + HostStyle.Settings.hairline + HostStyle.Settings.Space.s2 + listTitle.librarySize().width,
               height: HostStyle.Settings.Control.sm)
    }

    override func placeContent() {
        let line = HostStyle.Settings.hairline
        let height = HostStyle.Settings.Control.sm
        let capsuleWidth = 2 * buttonWidth + line
        withoutLayerActions { capsule.resize(to: NSRect(x: 0, y: 0, width: capsuleWidth, height: height)) }
        place(back, x: 0, y: 0, width: buttonWidth, height: height)
        place(forward, x: buttonWidth + line, y: 0, width: buttonWidth, height: height)
        divider.frame = NSRect(x: buttonWidth, y: HostStyle.Settings.Space.s1, width: line,
                               height: height - 2 * HostStyle.Settings.Space.s1)
        let size = listTitle.librarySize()
        place(listTitle, x: capsuleWidth + HostStyle.Settings.Space.s2, y: (height - size.height) / 2,
              width: size.width, height: size.height)
    }

    override func updateLayerColors() {
        withoutLayerActions {
            capsule.setFill(HostStyle.Chrome.glass(1))
            capsule.setBorder(HostStyle.Settings.cardLine, width: HostStyle.Settings.hairline)
        }
    }

    private static func button(_ icon: PhosphorIcon, title: String, action: @escaping () -> Void) -> PluginLibraryButton {
        let glyph = PluginLibraryGlyphView(icon, size: 14, color: HostStyle.Chrome.label)
        return PluginLibraryButton(title: title, content: PluginLibraryFixedFrame(glyph, width: HostStyle.Settings.navigationButtonWidth,
                                                                                 height: HostStyle.Settings.Control.sm),
                                   action: action)
    }
}
