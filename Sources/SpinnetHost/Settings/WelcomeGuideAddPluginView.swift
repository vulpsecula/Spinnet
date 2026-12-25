import AppKit
import SpinnetCore

/// The Add a Plugin step's column: a Marketplace row that installs Smart
/// Jump, then its Library card, which is dragged into a Slot of the user's
/// own Menu on the stage. Both are the ones the Menu page has.
final class WelcomeGuideAddPluginView: WelcomeGuideColumnView {
    private let officialPlugins: OfficialPluginInstallModel
    private let menuSource: WelcomeGuideMenuSource
    private let plugin: OfficialPlugin
    private let steps = [WelcomeGuideRowView(.number(1), title: ""), WelcomeGuideRowView(.number(2), title: "")]
    private let place = PrivacyVerticalLayout()
    /// What the step before could not install, and that Back tries again.
    private let failed = WelcomeGuideRowView(.attention, title: "")
    private let failedCard: PrivacyCardLayout
    private var marketplaceRow: MarketplaceRowView?
    private var shownCard: CardState?

    /// What the Library card shows; it is made again when this changes.
    private struct CardState: Equatable {
        let preset: MenuItemPreset
        let slot: Int?
        let slotCount: Int
    }

    init(plugin: OfficialPlugin, officialPlugins: OfficialPluginInstallModel, menu: WelcomeGuideMenuSource) {
        self.plugin = plugin
        self.officialPlugins = officialPlugins
        menuSource = menu
        let failedContent = PrivacyVerticalLayout()
        failedContent.append(failed)
        failedCard = PrivacyCardLayout(content: failedContent)
        super.init()
        appendText(localized("More Plugins are in the Marketplace, and the ones you installed are in the Library. Add one to your Menu now."))
        appendCard(steps, bottom: HostStyle.Settings.Space.s5)
        append(place, bottom: HostStyle.Settings.Space.s5)
        append(failedCard)
        updatePlugin()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updatePlugin() {
        let practiceMenu = menuSource.practiceMenu()
        let slot = practiceMenu.openLinkSlot
        let preset = menuSource.preset(plugin.id)
        let installed = preset != nil
        steps[0].update(installed ? .done : .number(1), title: localized("Install \(plugin.title)"),
                        detail: localized("Spinnet lists what a Plugin can access before it installs it."), isCurrent: !installed)
        steps[1].update(slot != nil ? .done : .number(2), title: localized("Drag it onto the Menu"),
                        detail: slot.map { localized("It is in Slot \($0 + 1).") }
                            ?? localized("Let it go on an empty Slot, or between two Slots for a new one."),
                        isCurrent: installed && slot == nil)
        // This step's own Plugin says so in its row.
        let failures = officialPlugins.failedNames.filter { $0 != plugin.title }
        failed.update(.attention, title: WelcomeGuideStep.failedInstallsNote(failures))
        if failedCard.isHidden != failures.isEmpty {
            failedCard.isHidden = failures.isEmpty
            invalidatePrivacyLayout()
        }
        if let preset {
            showCard(CardState(preset: preset, slot: slot, slotCount: practiceMenu.slotCount))
        } else {
            showMarketplaceRow()
        }
    }

    private func show(_ view: NSView, under title: String) {
        place.setRows([.init(view: PrivacySectionHeading(title), bottom: HostStyle.Settings.sectionHeadingGap), .init(view: view)])
    }

    private func showMarketplaceRow() {
        shownCard = nil
        let state: PluginRepositoryModel.InstallState = switch officialPlugins.state(for: plugin.id) {
        case .notInstalled, .installed: .available
        case .downloading: officialPlugins.pendingReview.isEmpty ? .downloading : .awaitingReview
        case .failed(let message): .failed(message)
        }
        let content = MarketplaceRowView.Content(plugin: PublishedPlugin(id: plugin.id, releaseTitle: plugin.title, version: ""), state: state,
                                                 icon: plugin.symbolName.map(MenuItemIcon.init(symbolName:)), explanation: plugin.summary)
        let actions = MarketplaceRowView.Actions(install: { [officialPlugins] in officialPlugins.install($0.id) })
        if let marketplaceRow {
            marketplaceRow.update(content, actions: actions)
            invalidatePrivacyLayout()
            return
        }
        let row = MarketplaceRowView(content, actions: actions)
        marketplaceRow = row
        let card = PrivacyVerticalLayout()
        card.append(WelcomeGuideLibraryPiece(row))
        show(PrivacyCardLayout(content: card), under: localized("Marketplace"))
    }

    private func showCard(_ state: CardState) {
        guard shownCard != state else { return }
        marketplaceRow = nil
        shownCard = state
        let id = plugin.id
        let isPlaced = state.slot != nil
        let card = PluginLibraryRowView(
            preset: state.preset, version: menuSource.pluginVersion(id),
            place: state.slot.map { localized("Slot \($0 + 1)") } ?? localized("Not on the Menu"),
            slots: state.slot.map { [$0 + 1] } ?? [], slotCount: state.slotCount, source: "", updates: nil,
            help: isPlaced ? "" : localized("Drag it onto the Menu"), canFillSelectedSlot: !isPlaced, draggable: !isPlaced,
            onFill: { [menuSource] in if !isPlaced { _ = menuSource.addToMenu(id) } }, onRemove: nil)
        show(WelcomeGuideLibraryPiece(card, width: HostStyle.Settings.pluginCard.width), under: localized("Library"))
    }
}

/// Holds a piece of the Library or the Marketplace among the guide's rows.
private final class WelcomeGuideLibraryPiece: PrivacyLayoutView {
    private let piece: PluginLibraryLayout
    private let width: CGFloat?

    init(_ piece: PluginLibraryLayout, width: CGFloat? = nil) {
        self.piece = piece
        self.width = width
        super.init()
        setAccessibilityElement(false)
        addSubview(piece)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let width = min(width, self.width ?? width)
        let height = piece.measure(width: width).height
        place(piece, y: 0, width: width, height: height, placing: placing)
        return height
    }
}
