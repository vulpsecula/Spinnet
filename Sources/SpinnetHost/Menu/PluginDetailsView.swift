import AppKit
import SpinnetCore

/// What the details of a Plugin show: the same from its Library card and from
/// its Marketplace card.
struct PluginDetails: Equatable {
    enum Contents: Equatable {
        case reading
        case known(PluginManifest, packageRoot: URL?)
        /// Not readable before it is installed.
        case unavailable
        case failed

        var manifest: PluginManifest? {
            guard case .known(let manifest, _) = self else { return nil }
            return manifest
        }
    }

    struct Fact: Equatable {
        let title: String
        let value: String
    }

    let name: String
    /// "2.2.0, used in Slot 3".
    let subtitle: String
    var explanation: String?
    let icon: MenuItemIcon?
    var problem: String?
    let contents: Contents
    /// The access that is on. Nil while the Plugin is not installed.
    var allowed: Set<PluginCapability>?
    var releaseNotes: String?
    var releaseURL: URL?
    var facts: [Fact] = []

    /// One sentence on what a Plugin is for: its own, or for an Official
    /// Plugin that declares none the one the Welcome Guide offers it with.
    static func explanation(of id: PluginID, manifest: PluginManifest?) -> String? {
        manifest?.explanation ?? OfficialPlugin.all.first { $0.id == id }?.summary
    }

    /// The Commands in the order a Menu Item made from the Preset has them:
    /// its Primary Action, its Alternate Actions, then the rest.
    static func ordered(_ manifest: PluginManifest) -> [CommandDeclaration] {
        let first = ([manifest.defaultPrimaryCommand?.id].compactMap { $0 } + manifest.preset.defaultAlternateCommandIDs)
            .compactMap(manifest.command)
        return first + manifest.commands.filter { command in !first.contains { $0.id == command.id } }
    }
}

/// A Plugin's details, in the place of the list they were opened from: what
/// it is for, what it does, what it can reach, what is new and where it comes from.
final class PluginDetailsView: PluginLibraryLayout {
    /// More Actions than this are listed behind a link.
    static let listedActions = 6

    private let scroll = PluginLibraryScrollView()
    private let openAccess: () -> Void
    private let readAgain: () -> Void
    private(set) var details: PluginDetails?
    private var listsEveryAction = false

    init(openAccess: @escaping () -> Void = {}, readAgain: @escaping () -> Void = {}) {
        self.openAccess = openAccess
        self.readAgain = readAgain
        super.init()
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// `control` installs, updates or removes the Plugin; it is asked for only
    /// when something shown changed.
    func show(_ details: PluginDetails, control: NSView) {
        self.details = details
        group(localized("\(details.name) details"))
        rebuild(control)
    }

    private var control: NSView?

    private func rebuild(_ control: NSView) {
        guard let details else { return }
        self.control = control
        let offset = scroll.contentView.bounds.origin
        // Under the header, in line with the sections' titles.
        let texts = PluginLibraryStack()
        texts.insets = NSEdgeInsets(top: 0, left: HostStyle.Settings.Space.s1, bottom: 0, right: HostStyle.Settings.Space.s1)
        let lines = [details.problem.map { HostLabel($0, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refusedText) },
                     details.explanation.map { HostLabel($0, style: HostStyle.Settings.Font.bodyRegular) }].compactMap { $0 }
        texts.setViews(lines, spacing: HostStyle.Settings.Space.s2)
        var items: [PluginLibraryStack.Item] = [.init(header(details, control: control),
                                                      after: lines.isEmpty ? HostStyle.Settings.Space.s5 : HostStyle.Settings.Space.s3)]
        if !lines.isEmpty { items.append(.init(texts, after: HostStyle.Settings.Space.s5)) }
        for section in contentSections(details) + [releaseNotes(details), information(details)].compactMap({ $0 }) {
            items.append(.init(section, after: HostStyle.Settings.columnSectionGap))
        }
        scroll.list.items = items
        needsLayout = true
        layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: offset)
    }

    private func header(_ details: PluginDetails, control: NSView) -> NSView {
        let badge = MarketplacePluginBadge(title: details.name, icon: details.icon, side: HostStyle.Settings.marketplaceDetailsBadge)
        let name = HostLabel(details.name, style: HostStyle.Settings.Font.pageTitle)
        name.lineLimit = 1
        name.tracking = HostStyle.Settings.pageTitleTracking
        name.accessibilityKind = .heading
        let subtitle = HostLabel(details.subtitle, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        subtitle.lineLimit = 2
        let labels = PluginLibraryStack()
        labels.setViews([name, subtitle], spacing: HostStyle.Settings.subtitleGap)
        return PluginLibraryLine([badge, labels, control], spacing: HostStyle.Settings.marketplaceHeaderGap, flexible: 1)
    }

    // MARK: What it does and can reach

    private func contentSections(_ details: PluginDetails) -> [NSView] {
        switch details.contents {
        case .known(let manifest, let root):
            return [actions(manifest, packageRoot: root), access(manifest, allowed: details.allowed)]
        case .reading:
            return [message(localized("Reading what it contains…"), leading: PluginLibraryProgressIndicator())]
        case .unavailable:
            return [message(localized("Listed once it is installed"))]
        case .failed:
            return [message(localized("What it contains could not be read"),
                            trailing: SettingsTextLinkButton(title: localized("Retry")) { [weak self] in self?.readAgain() })]
        }
    }

    private func message(_ text: String, leading: NSView? = nil, trailing: NSView? = nil) -> NSView {
        let label = HostLabel(text, style: HostStyle.Settings.Font.bodyRegular, color: HostStyle.Chrome.secondary)
        let views = [leading, label, trailing].compactMap { $0 }
        return PluginLibrarySectionView(title: localized("Actions"), count: nil, content: SettingsGroupedRowsView([
            Self.line(views, flexible: views.firstIndex { $0 === label }, spacing: HostStyle.Settings.Space.s2)
        ]))
    }

    private func actions(_ manifest: PluginManifest, packageRoot: URL?) -> NSView {
        let commands = PluginDetails.ordered(manifest)
        // The Plugin's own icon on every row would tell nothing apart.
        let hasIcons = commands.contains { $0.icon != nil }
        let folds = commands.count > Self.listedActions + 1
        var rows: [NSView] = (folds && !listsEveryAction ? Array(commands.prefix(Self.listedActions)) : commands).map { command in
            let icon = command.icon.map { MenuItemIcon(declaration: $0, packageRoot: packageRoot) }
                ?? MenuItemIcon(manifest: manifest, packageRoot: packageRoot)
            return SettingsControlRow(badge: hasIcons ? PluginBadgeView(side: HostStyle.Settings.badgeSize, icon: icon) : nil,
                                      title: command.title, detail: command.explanation)
        }
        if folds {
            let title = listsEveryAction ? localized("Show Fewer") : localized("Show All \(commands.count)")
            rows.append(Self.line([SettingsTextLinkButton(title: title) { [weak self] in
                guard let self, let control else { return }
                listsEveryAction.toggle()
                rebuild(control)
            }], minimumHeight: HostStyle.Settings.footerHeight))
        }
        return PluginLibrarySectionView(title: localized("Actions"), count: commands.count, content: SettingsGroupedRowsView(rows))
    }

    private func access(_ manifest: PluginManifest, allowed: Set<PluginCapability>?) -> NSView {
        let all = PluginAccess.all(of: manifest)
        var rows: [NSView] = (all.filter { !$0.isOptional } + all.filter(\.isOptional)).map { access in
            let state = allowed.map { $0.contains(access.capability) ? localized("On") : localized("Off") }
                ?? (access.isOptional ? localized("Optional") : nil)
            let label = state.map { HostLabel($0, style: HostStyle.Settings.Font.bodyRegular, color: HostStyle.Chrome.secondary) }
            return SettingsControlRow(title: access.title, detail: access.summary, controls: [label].compactMap { $0 })
        }
        if rows.isEmpty { rows = [SettingsControlRow(title: localized("Asks for no access"))] }
        let change = allowed == nil || all.isEmpty ? nil
            : SettingsTextLinkButton(title: localized("Change Access")) { [weak self] in self?.openAccess() }
        return PluginLibrarySectionView(title: localized("Access"), count: nil, action: change, content: SettingsGroupedRowsView(rows))
    }

    // MARK: Where it comes from

    private func releaseNotes(_ details: PluginDetails) -> NSView? {
        var rows: [NSView] = []
        if let notes = details.releaseNotes {
            let line = PluginLibraryLine([HostLabel(notes, style: HostStyle.Settings.Font.bodySm)], spacing: 0, flexible: 0)
            line.insets = NSEdgeInsets(top: HostStyle.Settings.Space.s3, left: HostStyle.Settings.Space.s4,
                                       bottom: HostStyle.Settings.Space.s3, right: HostStyle.Settings.Space.s4)
            rows.append(line)
        }
        if let url = details.releaseURL {
            rows.append(Self.line([SettingsTextLinkButton(title: localized("View Release on GitHub")) { NSWorkspace.shared.open(url) }],
                                  minimumHeight: HostStyle.Settings.footerHeight))
        }
        return rows.isEmpty ? nil : PluginLibrarySectionView(title: localized("Release Notes"), count: nil,
                                                             content: SettingsGroupedRowsView(rows))
    }

    private func information(_ details: PluginDetails) -> NSView? {
        guard !details.facts.isEmpty else { return nil }
        return PluginLibrarySectionView(title: localized("Information"), count: nil, content: SettingsGroupedRowsView(details.facts.map { fact in
            let value = HostLabel(fact.value, style: HostStyle.Settings.Font.bodyRegular, color: HostStyle.Chrome.secondary)
            value.alignment = .right
            value.lineLimit = 1
            value.truncationMode = .middle
            value.isSelectable = true
            return Self.line([HostLabel(fact.title, style: HostStyle.Settings.Font.body), value], flexible: 1)
        }))
    }

    private static func line(_ views: [NSView], flexible: Int? = nil, spacing: CGFloat = HostStyle.Settings.Space.s3,
                             minimumHeight: CGFloat = HostStyle.Settings.Control.md) -> PluginLibraryLine {
        let line = PluginLibraryLine(views, spacing: spacing, flexible: flexible)
        line.minimumHeight = minimumHeight
        line.insets = NSEdgeInsets(top: 0, left: HostStyle.Settings.Space.s4, bottom: 0, right: HostStyle.Settings.Space.s4)
        return line
    }

    override func measure(width: CGFloat) -> NSSize { scroll.list.measure(width: width) }

    override func placeContent() {
        scroll.frame = bounds
        scroll.layoutList()
    }
}

/// Back and Forward between a list of Plugins and one Plugin's details.
final class PluginDetailsNavigationView: PluginLibraryLayout {
    let back: PluginLibraryButton
    let forward: PluginLibraryButton
    private let divider = SettingsRowDividerView()
    private let capsule = SettingsCapsuleLayer()
    private let listTitle = HostLabel(style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.secondary)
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

    func update(list: String, showingDetails: Bool, canGoForward: Bool) {
        listTitle.text = list
        back.isEnabled = showingDetails
        back.content.alphaValue = showingDetails ? 1 : HostStyle.Settings.disabledStageControlOpacity
        forward.isEnabled = canGoForward
        forward.content.alphaValue = canGoForward ? 1 : HostStyle.Settings.disabledStageControlOpacity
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
        let dividerHeight = HostStyle.Settings.historyDividerHeight
        divider.frame = NSRect(x: buttonWidth, y: (height - dividerHeight) / 2, width: line, height: dividerHeight)
        let size = listTitle.librarySize()
        place(listTitle, x: capsuleWidth + HostStyle.Settings.Space.s2, y: (height - size.height) / 2,
              width: size.width, height: size.height)
    }

    override func updateLayerColors() {
        withoutLayerActions {
            let fill = HostStyle.Settings.buttonGlass
            capsule.setFill(fill.0, fill.1)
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
