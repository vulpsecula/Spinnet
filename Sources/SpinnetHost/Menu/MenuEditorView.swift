import SwiftUI
import SpinnetCore

/// The Plugin Library beside the Menu stage (#146, redrawn to Zeke's
/// Plugin Library designs): Library holds the installed Plugins, each
/// dragged onto the Menu as its Preset, with their updates; Marketplace
/// lists the Plugins published in a repository, to install.
struct MenuEditorView: View {
    let editor: HostConfigurationEditor
    /// The App whose App Overrides are edited, or nil for the default Menu.
    var app: AppBundleIdentifier? = nil
    @Binding var selectedMenuIndex: Int
    let placementMessage: String?
    let libraryPresetsForQuery: (String, LibraryFilter) -> [MenuItemPreset]
    /// The Plugin Tag filters the Library offers, All first.
    var libraryFilters: [LibraryFilter] = [.all]
    let onPresetPlacement: (String, Int) -> Bool
    var onInstallPlugin: () -> Void = {}
    var pluginSource: (PluginID) -> PluginInstallationSource = { _ in .unknown }
    var onPluginSettings: (PluginID) -> Void = { _ in }
    var onRemovePlugin: (MenuItemPreset) -> Void = { _ in }
    var refusedPluginsForQuery: (String) -> [RefusedPlugin] = { _ in [] }
    var onRemoveRefusedPlugin: (RefusedPlugin) -> Void = { _ in }
    /// Check for Update and Update for Plugins with an Update Source.
    var pluginUpdates: PluginUpdatesModel?
    /// The published Plugins Marketplace lists.
    var repositories: PluginRepositoryModel?
    /// Library or Marketplace, kept by the Settings model so it survives a
    /// page change.
    @Binding var tab: Tab

    @State private var searchText = ""
    @State private var libraryFilter: LibraryFilter = .all
    @State private var libraryList: LibraryList = .installed
    @State private var marketplaceFilter: MarketplaceFilter = .all
    @State private var marketplaceSort: MarketplaceSort = .newest
    @State private var addsRepository = false
    /// The Preset being dragged out of the Library.
    @State private var draggedPresetID: String?
    @FocusState private var searchFocused: Bool

    enum Tab: Hashable { case library, marketplace }
    enum LibraryList: Hashable { case installed, updates }
    enum MarketplaceFilter: Hashable, CaseIterable { case all, notInstalled, installed }
    enum MarketplaceSort: Hashable { case newest, name }

    /// The panel's width beside the Menu stage.
    static let width: CGFloat = 452

    static func libraryPresetDragProvider(for pluginID: String) -> NSItemProvider {
        NSItemProvider(object: NSString(string: pluginID))
    }

    private var libraryPresets: [MenuItemPreset] {
        libraryPresetsForQuery(searchText, activeLibraryFilter)
    }

    /// The chosen filter while the Library still offers it, else All.
    private var activeLibraryFilter: LibraryFilter {
        libraryFilters.contains(libraryFilter) ? libraryFilter : .all
    }

    private var selectedSlotIsOccupied: Bool {
        let slots = editor.configuration.menu.slots(for: app)
        guard slots.indices.contains(selectedMenuIndex) else { return false }
        return slots[selectedMenuIndex].item != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            tabs.padding(.top, 16)
            searchRow.padding(.top, 12)
            chips.padding(.top, 10)
            switch tab {
            case .library: libraryContent
            case .marketplace: marketplaceContent
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            // ⌘K still reaches the search field, without a hint on show.
            Button(localized("Search")) { searchFocused = true }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .sheet(isPresented: $addsRepository) {
            if let repositories { AddRepositorySheet(repositories: repositories) }
        }
        .onChange(of: tab) { _ in searchText = "" }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Plugin Library"))
    }

    // MARK: Header

    private var tabs: some View {
        HStack(spacing: 0) {
            tabButton(.library, title: localized("Library"))
            tabButton(.marketplace, title: localized("Marketplace"))
        }
        .padding(3)
        .frame(height: 34)
        .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.07)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Library or Marketplace"))
    }

    private func tabButton(_ value: Tab, title: String) -> some View {
        let isSelected = tab == value
        return Button { withAnimation(HostMotion.settle.animation) { tab = value } } label: {
            Text(title)
                .hostFont(size: 13, weight: isSelected ? .semibold : .medium)
                .foregroundStyle(isSelected ? SwiftUIHostStyle.Chrome.label : SwiftUIHostStyle.Chrome.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if isSelected {
                        Capsule().fill(SwiftUIHostStyle.Chrome.glass(1))
                            .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.14), radius: 2, y: 1)
                            .overlay(Capsule().strokeBorder(SwiftUIHostStyle.Chrome.line(0.05), lineWidth: 0.5))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Phosphor(.magnifyingGlass, size: 15)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                TextField(tab == .library ? localized("Search Plugins, Presets and Commands…")
                          : localized("Search published Plugins…"), text: $searchText)
                    .textFieldStyle(.plain)
                    .hostFont(size: 13)
                    .focused($searchFocused)
                    .accessibilityLabel(tab == .library ? localized("Search Library") : localized("Search Marketplace"))
            }
            .padding(.leading, 12)
            .padding(.trailing, 12)
            .frame(height: 32)
            .background(Capsule().fill(SwiftUIHostStyle.Chrome.glass(1))
                .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.08), radius: 2, y: 1)
                .overlay(Capsule().strokeBorder(SwiftUIHostStyle.Chrome.line(0.06), lineWidth: 0.5)))
            refreshButton
            optionsMenu
        }
    }

    @ViewBuilder private var refreshButton: some View {
        switch tab {
        case .library:
            if let pluginUpdates {
                LibraryRefreshButton(updates: pluginUpdates)
            }
        case .marketplace:
            MarketplaceRefreshButton(repositories: repositories)
        }
    }

    private var optionsMenu: some View {
        Menu {
            switch tab {
            case .library:
                Button(localized("Install or Update Plugin…"), action: onInstallPlugin)
                if let pluginUpdates {
                    Divider()
                    LibraryUpdateSettings(updates: pluginUpdates)
                }
            case .marketplace:
                if let repositories {
                    MarketplaceRepositoryItems(repositories: repositories, addRepository: { addsRepository = true })
                }
                Divider()
                Button(localized("Install Plugin from File…"), action: onInstallPlugin)
            }
        } label: {
            Phosphor(.faders, size: 16)
                .foregroundStyle(SwiftUIHostStyle.Chrome.body)
                .frame(width: 32, height: 32)
                .background(Circle().fill(SwiftUIHostStyle.Chrome.glass(1))
                    .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.08), radius: 2, y: 1)
                    .overlay(Circle().strokeBorder(SwiftUIHostStyle.Chrome.line(0.06), lineWidth: 0.5)))
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(tab == .library ? localized("Install Plugins and update settings") : localized("Repositories"))
        .accessibilityLabel(tab == .library ? localized("Install Plugins and update settings") : localized("Repositories"))
    }

    // MARK: Chips

    @ViewBuilder private var chips: some View {
        switch tab {
        case .library:
            // All and the first Plugin Tags as chips; the rest under More.
            let shown = Array(libraryFilters.prefix(5))
            let more = Array(libraryFilters.dropFirst(5))
            HStack(spacing: 6) {
                ForEach(shown, id: \.self) { filter in
                    FilterChip(title: filter.title, icon: Self.icon(for: filter), isSelected: filter == activeLibraryFilter) {
                        libraryFilter = filter
                    }
                }
                if !more.isEmpty {
                    Menu {
                        ForEach(more, id: \.self) { filter in
                            Button(filter.title) { libraryFilter = filter }
                        }
                    } label: {
                        Phosphor(.dotsThree, size: 15)
                            .foregroundStyle(more.contains(activeLibraryFilter) ? Color.white : SwiftUIHostStyle.Chrome.body)
                            .frame(width: 34, height: 28)
                            .background(Capsule().fill(more.contains(activeLibraryFilter) ? AnyShapeStyle(SwiftUIHostStyle.accentGradient)
                                                       : AnyShapeStyle(SwiftUIHostStyle.Chrome.glass(1))))
                            .overlay(Capsule().strokeBorder(SwiftUIHostStyle.Chrome.line(0.06), lineWidth: 0.5))
                            .contentShape(Capsule())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel(localized("More Plugin Tags"))
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(localized("Filter Library by Plugin Tag"))
        case .marketplace:
            HStack(spacing: 6) {
                ForEach(MarketplaceFilter.allCases, id: \.self) { filter in
                    FilterChip(title: filter.title, icon: filter.icon, isSelected: filter == marketplaceFilter) {
                        marketplaceFilter = filter
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(localized("Filter Marketplace"))
        }
    }

    static func icon(for filter: LibraryFilter) -> PhosphorIcon? {
        guard case .tag(let tag) = filter else { return nil }
        switch tag {
        case .window: return .appWindow
        case .media: return .musicNotes
        case .apps: return .squaresFour
        case .text: return .textAa
        case .clipboard: return .clipboardText
        case .files: return .folderSimple
        case .browser: return .globe
        case .developer: return .code
        case .system: return .cpu
        @unknown default: return .puzzlePiece
        }
    }

    // MARK: Library

    private var libraryContent: some View {
        let presets = libraryPresets
        let refused = refusedPluginsForQuery(searchText)
        let updatable = presets.filter { pluginUpdates?.status(for: $0.pluginID) == .available }
        return VStack(alignment: .leading, spacing: 0) {
            DiscoverCard { withAnimation(HostMotion.settle.animation) { tab = .marketplace } }
                .padding(.top, 14)
            HStack(spacing: 22) {
                listTab(.installed, title: localized("Installed (\(presets.count))"), dot: false)
                if pluginUpdates != nil {
                    listTab(.updates, title: localized("Updates (\(pluginUpdates?.availableUpdateCount ?? 0))"),
                            dot: (pluginUpdates?.availableUpdateCount ?? 0) > 0)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(SwiftUIHostStyle.Chrome.line(0.10)).frame(height: 0.5) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(localized("Installed or Updates"))
            ScrollView { HostScrolled {
                VStack(alignment: .leading, spacing: 8) {
                    switch libraryList {
                    case .installed:
                        if presets.isEmpty && refused.isEmpty {
                            emptyState(title: searchText.isEmpty ? localized("No Plugins Installed") : localized("No Presets Found"),
                                       detail: searchText.isEmpty ? localized("Browse the Marketplace or install a Plugin from a file.")
                                           : localized("Try a different search."))
                        }
                        ForEach(presets, id: \.id) { preset in
                            draggablePluginRow(preset)
                        }
                        if !refused.isEmpty {
                            Text(localized("Refused · \(refused.count)"))
                                .panelSectionLabel(color: SwiftUIHostStyle.Chrome.refused)
                                .padding(EdgeInsets(top: 6, leading: 4, bottom: 0, trailing: 4))
                            ForEach(refused, id: \.id) { plugin in
                                refusedPluginRow(plugin)
                            }
                        }
                    case .updates:
                        if let pluginUpdates {
                            UpdatesList(updates: pluginUpdates, presets: updatable, rows: { preset in
                                pluginRow(preset)
                            })
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 8)
            } }
            footnote(placementMessage ?? localized("Drag a Plugin onto the Menu."))
        }
    }

    private func listTab(_ value: LibraryList, title: String, dot: Bool) -> some View {
        let isSelected = libraryList == value
        return Button { withAnimation(HostMotion.settle.animation) { libraryList = value } } label: {
            HStack(alignment: .top, spacing: 3) {
                Text(title)
                    .hostFont(size: 13, weight: isSelected ? .semibold : .medium)
                    .foregroundStyle(isSelected ? SwiftUIHostStyle.Chrome.label : SwiftUIHostStyle.Chrome.secondary)
                if dot {
                    Circle().fill(Color.accentColor).frame(width: 6, height: 6).offset(y: -1)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 9)
            .overlay(alignment: .bottom) {
                Capsule().fill(Color.accentColor).frame(height: 2.5)
                    .opacity(isSelected ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func emptyState(title: String, detail: String) -> some View {
        VStack(spacing: 6) {
            Phosphor(.magnifyingGlass, size: 22).foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
            Text(title).hostFont(HostStyle.TextStyle.bodyEmphasis)
            Text(detail).hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .hostFont(size: 11.5)
            .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(EdgeInsets(top: 6, leading: 8, bottom: 14, trailing: 8))
    }

    @ViewBuilder
    private func draggablePluginRow(_ preset: MenuItemPreset) -> some View {
        if preset.isAvailable {
            pluginRow(preset)
                // The row stays behind, faint, while its Preset is dragged.
                .opacity(draggedPresetID == preset.id ? 0.35 : 1)
                .onDrag {
                    // The ghost carries the Preset and says where it lands;
                    // the system's drag image stays empty.
                    if let window = NSApp.keyWindow {
                        draggedPresetID = preset.id
                        MenuDragGhost.begin(
                            in: window,
                            icon: MenuDragGhost.iconImage(MenuItemIcon(preset: preset), appearance: window.effectiveAppearance),
                            title: preset.name, at: NSEvent.mouseLocation, followsPointer: true,
                            onEnd: { draggedPresetID = nil })
                    }
                    return Self.libraryPresetDragProvider(for: preset.id)
                } preview: {
                    // Next to nothing, but something: an empty preview could
                    // fall back to a picture of the row.
                    Color.white.opacity(0.01).frame(width: 2, height: 2)
                }
        } else {
            pluginRow(preset)
        }
    }

    private func pluginRow(_ preset: MenuItemPreset) -> some View {
        let slots = slotNumbers(of: preset.pluginID)
        return PluginLibraryRow(
            preset: preset,
            version: editor.installedPlugins.manifest(preset.pluginID)?.version.description ?? "",
            place: slots.isEmpty ? localized("Not in Menu")
                : localized("In Slot \(slots.map(String.init).joined(separator: ", "))"),
            source: pluginSource(preset.pluginID).localizedTitle,
            updates: pluginUpdates,
            help: presetActionHelp(preset),
            canFillSelectedSlot: !selectedSlotIsOccupied && preset.isAvailable,
            onFill: {
                guard preset.isAvailable else { return }
                _ = onPresetPlacement(preset.id, selectedMenuIndex)
            },
            onSettings: { onPluginSettings(preset.pluginID) },
            onRemove: { onRemovePlugin(preset) }
        )
    }

    /// The Slots each Plugin's Menu Items occupy in the Menu being edited.
    private func slotNumbers(of pluginID: PluginID) -> [Int] {
        let configuration = editor.configuration
        return configuration.menu.slots(for: app).enumerated().compactMap { index, slot in
            guard let item = slot.item,
                  configuration.actions.first(where: { $0.id == item.primaryActionID })?.pluginID == pluginID else { return nil }
            return index + 1
        }
    }

    /// An installed Plugin this launch did not load: listed in red so the
    /// user can see why and remove it.
    private func refusedPluginRow(_ plugin: RefusedPlugin) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Phosphor(.warning, size: 24)
                .foregroundStyle(SwiftUIHostStyle.Chrome.refused)
                .frame(width: 30, height: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(plugin.libraryName)
                    .hostFont(size: 13.5, weight: .semibold)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                Text(plugin.reason)
                    .hostFont(size: 12)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.refusedText)
                    .fixedSize(horizontal: false, vertical: true)
                if let pluginUpdates {
                    PluginUpdateControls(updates: pluginUpdates, pluginID: plugin.id, pluginName: plugin.libraryName)
                }
            }
            Spacer(minLength: 0)
            CircleToolButton(icon: .trash, label: localized("Remove Plugin: \(plugin.libraryName)"), size: 30) {
                onRemoveRefusedPlugin(plugin)
            }
            .help(localized("Remove this Plugin from the Library"))
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 10))
        .background(LibraryRowCard())
        .help(pluginSource(plugin.id).localizedTitle)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(plugin.libraryAccessibilityLabel)
    }

    private func presetActionHelp(_ preset: MenuItemPreset) -> String {
        guard preset.isAvailable else { return localized("This Preset is unavailable") }
        guard preset.readiness == .readyToUse else { return localized("This Preset requires setup before it can be added") }
        return selectedSlotIsOccupied
            ? localized("Drag this Preset to an empty Slot to add it")
            : localized("Add to selected empty Slot or drag it to a Slot")
    }

    // MARK: Marketplace

    @ViewBuilder private var marketplaceContent: some View {
        if let repositories {
            MarketplaceList(repositories: repositories, search: searchText, filter: marketplaceFilter,
                            sort: $marketplaceSort)
        }
    }
}

/// The Library's refresh: Check All for Updates, turning while it checks.
private struct LibraryRefreshButton: View {
    @ObservedObject var updates: PluginUpdatesModel

    var body: some View {
        CircleToolButton(icon: .arrowClockwise, label: localized("Check All for Updates"), spins: updates.isCheckingAll) {
            updates.checkNow()
        }
        .disabled(updates.isCheckingAll || !updates.canCheckAll)
        .help(updates.canCheckAll ? localized("Check All for Updates") : localized("No installed Plugin declares an Update Source."))
    }
}

/// Lists the Marketplace's repository again; turns while it lists.
private struct MarketplaceRefreshButton: View {
    let repositories: PluginRepositoryModel?

    var body: some View {
        if let repositories {
            Observed(repositories: repositories)
        }
    }

    private struct Observed: View {
        @ObservedObject var repositories: PluginRepositoryModel

        var body: some View {
            CircleToolButton(icon: .arrowClockwise, label: localized("Refresh Marketplace"),
                             spins: repositories.listing == .loading, action: repositories.refresh)
                .disabled(repositories.isInstalling || repositories.listing == .loading)
                .help(localized("Refresh Marketplace"))
        }
    }
}

/// The Library's options: Auto-update, the summary after updating and the
/// recent updates.
private struct LibraryUpdateSettings: View {
    @ObservedObject var updates: PluginUpdatesModel

    var body: some View {
        Toggle(localized("Update Plugins automatically"), isOn: $updates.checksAutomatically)
        PluginUpdateMenuItems(updates: updates)
    }
}

/// The Updates list: each Plugin with an update, Update All, and when the
/// last check ran or why it failed.
private struct UpdatesList<Row: View>: View {
    @ObservedObject var updates: PluginUpdatesModel
    let presets: [MenuItemPreset]
    @ViewBuilder let rows: (MenuItemPreset) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(updates.isCheckingAll ? localized("Checking for updates…")
                         : presets.isEmpty ? localized("All Plugins are up to date")
                         : presets.count == 1 ? localized("1 Plugin update available")
                         : localized("\(presets.count) Plugin updates available"))
                        .hostFont(size: 13, weight: .semibold)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    if let failure = updates.runFailure {
                        Text(failure).hostFont(size: 11.5).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let last = updates.shownLastCheck {
                        Text(localized("Last checked \(last.formatted(.relative(presentation: .named).locale(HostLocalization.locale)))"))
                            .hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    }
                }
                Spacer(minLength: 0)
                if presets.count > 1 {
                    Button(localized("Update All"), action: updates.updateAll)
                        .buttonStyle(PanelPillButtonStyle(prominent: true))
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)
            ForEach(presets, id: \.id) { preset in rows(preset) }
        }
    }
}

/// A round tool beside the search field: 32 points, on white.
private struct CircleToolButton: View {
    let icon: PhosphorIcon
    let label: String
    var size: CGFloat = 32
    var spins = false
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            // While it works the glyph turns, in the accent, rather than
            // giving way to a spinner.
            TimelineView(.animation(paused: !spins || reduceMotion)) { context in
                Phosphor(icon, size: size * 0.5)
                    .foregroundStyle(spins ? Color.accentColor : SwiftUIHostStyle.Chrome.body)
                    .rotationEffect(.degrees(spins && !reduceMotion
                        ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360 : 0))
            }
            .frame(width: size, height: size)
            .background(Circle().fill(SwiftUIHostStyle.Chrome.glass(1))
                .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(isHovered && isEnabled ? 0.16 : 0.08), radius: 2, y: 1)
                .overlay(Circle().strokeBorder(SwiftUIHostStyle.Chrome.line(0.06), lineWidth: 0.5)))
            .contentShape(Circle())
            .opacity(isEnabled || spins ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(label)
    }
}

/// A filter chip: the accent when chosen, white otherwise, with its icon.
private struct FilterChip: View {
    let title: String
    let icon: PhosphorIcon?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Phosphor(icon, size: 14) }
                Text(title).hostFont(size: 12.5, weight: .semibold).lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.white : SwiftUIHostStyle.Chrome.body)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background {
                if isSelected {
                    Capsule().fill(SwiftUIHostStyle.accentGradient)
                        .shadow(color: SwiftUIHostStyle.accentShadow.opacity(0.3), radius: 2, y: 1)
                } else {
                    Capsule().fill(SwiftUIHostStyle.Chrome.glass(1))
                        .overlay(Capsule().strokeBorder(SwiftUIHostStyle.Chrome.line(0.06), lineWidth: 0.5))
                }
            }
            .contentShape(Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The Library's way to the Marketplace: a pale accent card with a stack of
/// puzzle tiles.
private struct DiscoverCard: View {
    let browse: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Phosphor(.sparkle, size: 19).foregroundStyle(Color.accentColor)
                    Text(localized("Discover More Plugins"))
                        .hostFont(size: 15.5, weight: .bold)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                }
                Text(localized("Extend Spinnet with community Plugins."))
                    .hostFont(size: 12)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                Button(action: browse) {
                    HStack(spacing: 5) {
                        Text(localized("Browse Marketplace"))
                        Phosphor(.arrowRight, size: 12)
                    }
                    .hostFont(size: 12.5, weight: .semibold)
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(Capsule().fill(SwiftUIHostStyle.Chrome.glass(1))
                        .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.10), radius: 3, y: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            Spacer(minLength: 8)
            PuzzleTiles().frame(width: 92, height: 80).accessibilityHidden(true)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 12))
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color.accentColor.opacity(0.10), Color.accentColor.opacity(0.05)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.10), lineWidth: 0.5))
        }
        .accessibilityElement(children: .contain)
    }
}

/// Two tilted glass tiles, the front one carrying a puzzle piece.
private struct PuzzleTiles: View {
    var body: some View {
        ZStack {
            tile(opacity: 0.45).offset(x: 6, y: 9)
            tile(opacity: 1)
                .overlay(Phosphor(.puzzlePiece, size: 30).foregroundStyle(.white).shadow(color: .black.opacity(0.12), radius: 1, y: 1))
        }
        .rotationEffect(.degrees(-14))
    }

    private func tile(opacity: Double) -> some View {
        RoundedRectangle(cornerRadius: 15, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0xBFD6FF), Color(hex: 0x6E9BF5)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.1)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .frame(width: 58, height: 58)
            .shadow(color: Color(hex: 0x3D6FD8).opacity(0.28), radius: 8, y: 6)
            .opacity(opacity)
    }
}

/// A row's card: white on the panel, a soft shadow under it.
private struct LibraryRowCard: View {
    var isHovered = false

    var body: some View {
        RoundedRectangle(cornerRadius: 13, style: .continuous)
            .fill(SwiftUIHostStyle.Chrome.glass(1))
            .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(isHovered ? 0.12 : 0.06), radius: isHovered ? 5 : 3, y: 1)
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(SwiftUIHostStyle.Chrome.line(0.05), lineWidth: 0.5))
    }
}

/// The Marketplace's repository choice, as menu items.
private struct MarketplaceRepositoryItems: View {
    @ObservedObject var repositories: PluginRepositoryModel
    let addRepository: () -> Void

    var body: some View {
        Picker(localized("Repository"), selection: Binding(
            get: { repositories.selectedSource }, set: { repositories.select($0) }
        )) {
            ForEach(repositories.repositories, id: \.github) { source in
                Text(source.github).tag(source)
            }
        }
        .pickerStyle(.inline)
        .disabled(repositories.isInstalling)
        Divider()
        Button(localized("Add Repository…"), action: addRepository)
            .disabled(repositories.isInstalling)
        Button(localized("Remove Repository"), action: repositories.removeSelected)
            .disabled(!repositories.canRemoveSelected)
    }
}

/// Adds a public GitHub repository to the Marketplace.
private struct AddRepositorySheet: View {
    @ObservedObject var repositories: PluginRepositoryModel
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("Add Repository")).font(.title3.weight(.semibold))
            Text(localized("Browse published Plugins from a public GitHub repository. Installing checks compatibility and any requested access."))
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(localized("GitHub repository (owner/name or URL)"), text: $input)
                .textFieldStyle(.roundedBorder)
            if let error = repositories.repositoryError {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button(localized("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(localized("Add Repository")) {
                    if repositories.addRepository(input) { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 440)
    }
}

extension MenuEditorView.MarketplaceFilter {
    var title: String {
        switch self {
        case .all: return localized("All")
        case .notInstalled: return localized("Not Installed")
        case .installed: return localized("Installed")
        }
    }

    var icon: PhosphorIcon? {
        switch self {
        case .all: return nil
        case .notInstalled: return .downloadSimple
        case .installed: return .checkCircle
        }
    }
}

/// The Plugins published in the chosen repository: All Plugins with its
/// count and order, then a row each with Install or where it stands.
private struct MarketplaceList: View {
    @ObservedObject var repositories: PluginRepositoryModel
    let search: String
    let filter: MenuEditorView.MarketplaceFilter
    @Binding var sort: MenuEditorView.MarketplaceSort

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(localized("All Plugins (\(plugins.count))"))
                    .hostFont(size: 13, weight: .semibold)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 9)
                    .overlay(alignment: .bottom) { Capsule().fill(Color.accentColor).frame(height: 2.5) }
                Spacer(minLength: 0)
                Menu {
                    Picker(localized("Sort by"), selection: $sort) {
                        Text(localized("Newest")).tag(MenuEditorView.MarketplaceSort.newest)
                        Text(localized("Name")).tag(MenuEditorView.MarketplaceSort.name)
                    }
                    .pickerStyle(.inline)
                } label: {
                    HStack(spacing: 5) {
                        Text(sort == .newest ? localized("Sort by: Newest") : localized("Sort by: Name"))
                        Phosphor(.caretDown, size: 10)
                    }
                    .hostFont(size: 12, weight: .medium)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.body)
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(Capsule().fill(SwiftUIHostStyle.Chrome.glass(1))
                        .overlay(Capsule().strokeBorder(SwiftUIHostStyle.Chrome.line(0.06), lineWidth: 0.5)))
                    .contentShape(Capsule())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .padding(.bottom, 6)
            }
            .padding(.top, 16)
            .overlay(alignment: .bottom) { Rectangle().fill(SwiftUIHostStyle.Chrome.line(0.10)).frame(height: 0.5) }
            ScrollView { HostScrolled {
                VStack(alignment: .leading, spacing: 8) { contents }
                    .padding(.top, 10)
                    .padding(.bottom, 8)
            } }
            Text(localized("From \(repositories.selectedSource.github)"))
                .hostFont(size: 11.5)
                .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                .frame(maxWidth: .infinity)
                .padding(EdgeInsets(top: 6, leading: 8, bottom: 14, trailing: 8))
        }
        // Shown, Marketplace lists the repository's releases; the model
        // ignores requests while it is not open.
        .onAppear {
            if !repositories.isPresented { repositories.open() }
            else if repositories.listing == .idle { repositories.refresh() }
        }
        .sheet(item: Binding(
            get: { repositories.pendingReview },
            set: { if $0 == nil { repositories.cancelReview() } }
        )) { installation in
            PluginInstallSheet(installation: installation, onCancel: repositories.cancelReview,
                               onInstall: repositories.confirmReview)
        }
    }

    private var plugins: [PublishedPlugin] {
        guard case .loaded(let listing) = repositories.listing else { return [] }
        var plugins = listing.plugins.filter { plugin in
            search.isEmpty || plugin.releaseTitle.localizedCaseInsensitiveContains(search)
                || plugin.id.rawValue.localizedCaseInsensitiveContains(search)
        }
        switch filter {
        case .all: break
        case .installed: plugins = plugins.filter { repositories.state(for: $0) == .installed }
        case .notInstalled: plugins = plugins.filter { repositories.state(for: $0) != .installed }
        }
        if sort == .name {
            plugins.sort { $0.releaseTitle.localizedStandardCompare($1.releaseTitle) == .orderedAscending }
        }
        return plugins
    }

    @ViewBuilder private var contents: some View {
        switch repositories.listing {
        case .idle, .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(localized("Loading Plugins…")).hostFont(size: 12.5).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        case .failed(let message):
            VStack(spacing: 8) {
                Text(message).hostFont(size: 12).foregroundStyle(.orange).multilineTextAlignment(.center)
                Button(localized("Retry"), action: repositories.refresh)
                    .buttonStyle(PanelPillButtonStyle(prominent: false))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        case .loaded(let listing):
            if listing.isTruncated {
                Text(localized("Showing the first 1,000 releases; more may exist."))
                    .hostFont(size: 11.5).foregroundStyle(.orange)
            }
            let plugins = self.plugins
            if plugins.isEmpty {
                Text(search.isEmpty && filter == .all ? localized("No published Plugins found in this repository.")
                     : localized("No matching Plugins."))
                    .hostFont(size: 12.5)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }
            ForEach(plugins) { plugin in
                MarketplaceRow(plugin: plugin, state: repositories.state(for: plugin),
                               isBusy: repositories.isInstalling) { repositories.install(plugin) }
            }
        }
    }
}

/// A published Plugin: its name, identifier and version, and Install, or
/// Installed, or where its installation stands.
private struct MarketplaceRow: View {
    let plugin: PublishedPlugin
    let state: PluginRepositoryModel.InstallState
    let isBusy: Bool
    let install: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            Phosphor(.puzzlePiece, size: 26)
                .foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(plugin.releaseTitle)
                        .hostFont(size: 13.5, weight: .semibold)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                        .lineLimit(1)
                    Text(plugin.version)
                        .hostFont(size: 12, weight: .medium)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
                }
                Text(plugin.id.rawValue)
                    .hostFont(size: 12)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if case .failed(let message) = state {
                    Text(message).hostFont(size: 11.5).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            switch state {
            case .installed:
                HStack(spacing: 4) {
                    Phosphor(.checkCircle, size: 14)
                    Text(localized("Installed"))
                }
                .hostFont(size: 12, weight: .semibold)
                .foregroundStyle(Color(hex: 0x1E9E4A))
            case .downloading:
                ProgressView().controlSize(.small)
                    .accessibilityLabel(localized("Installing \(plugin.releaseTitle)"))
            case .awaitingReview:
                Text(localized("Waiting for review")).hostFont(size: 12).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
            case .available, .failed:
                Button(action: install) {
                    HStack(spacing: 5) {
                        Phosphor(.downloadSimple, size: 13)
                        Text(state == .available ? localized("Install") : localized("Retry"))
                    }
                }
                .buttonStyle(PanelPillButtonStyle(prominent: state == .available, height: 28))
                .disabled(isBusy)
                .accessibilityLabel(localized("Install \(plugin.releaseTitle)"))
            }
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 10))
        .frame(minHeight: 56)
        .background(LibraryRowCard(isHovered: isHovered))
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(plugin.releaseTitle)
    }
}

/// An installed Plugin in the Library, as the Plugin Library design draws
/// it: its icon, name and version, where its Menu Items are, Configure and
/// Remove. Dragged onto the Menu it places its Preset.
private struct PluginLibraryRow: View {
    let preset: MenuItemPreset
    let version: String
    let place: String
    let source: String
    let updates: PluginUpdatesModel?
    let help: String
    let canFillSelectedSlot: Bool
    let onFill: () -> Void
    let onSettings: () -> Void
    let onRemove: () -> Void
    @State private var isHovered = false

    var body: some View {
        let status = updates?.status(for: preset.pluginID)
        let warning = (status == .failed || status == .refused) ? updates?.message(for: preset.pluginID) : nil
        HStack(spacing: 12) {
            MenuItemIconImage(icon: MenuItemIcon(preset: preset), side: 28)
                .hostFont(size: 22)
                .foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(preset.name)
                        .hostFont(size: 13.5, weight: .semibold)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                        .lineLimit(1)
                    versionText
                    if preset.isAvailable, preset.readiness != .readyToUse {
                        Text(localized("Setup"))
                            .hostFont(size: 10.5, weight: .semibold)
                            .foregroundStyle(SwiftUIHostStyle.dynamic(light: 0x9A4A00, dark: 0xFFB45C))
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(Capsule().fill(Color(red: 217 / 255, green: 106 / 255, blue: 0).opacity(0.13)))
                    }
                }
                Text(warning ?? place)
                    .hostFont(size: 12)
                    .foregroundStyle(warning == nil ? SwiftUIHostStyle.Chrome.secondary : Color.orange)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(warning ?? "\(place) · \(source)")
            }
            Spacer(minLength: 6)
            if status == .available, let updates {
                Button(localized("Update")) { updates.reviewUpdate(for: preset.pluginID) }
                    .buttonStyle(PanelPillButtonStyle(prominent: true, height: 28))
                    .accessibilityLabel(localized("Update \(preset.name) to \(updates.availableVersion(for: preset.pluginID) ?? "")"))
            } else if status == .checking {
                ProgressView().controlSize(.small).frame(width: 28, height: 28)
            }
            Button(action: onSettings) {
                HStack(spacing: 5) {
                    Phosphor(.gearSix, size: 14)
                    Text(localized("Configure"))
                }
            }
            .buttonStyle(PanelOutlineButtonStyle())
            .help(localized("Plugin Settings — Grant Access"))
            .accessibilityLabel(localized("Plugin Settings: \(preset.name)"))
            CircleToolButton(icon: .trash, label: localized("Remove Plugin: \(preset.name)"), size: 30, action: onRemove)
                .help(localized("Remove this Plugin from the Library"))
        }
        .padding(EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 10))
        .frame(minHeight: 56)
        .background(LibraryRowCard(isHovered: isHovered))
        .opacity(preset.isAvailable ? 1 : 0.45)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .help(preset.localizedUnavailableReason ?? help)
        .contextMenu {
            if canFillSelectedSlot {
                Button(localized("Add to Selected Slot"), action: onFill)
                Divider()
            }
            Button(localized("Plugin Settings…"), action: onSettings)
            if let updates, updates.offersUpdates(for: preset.pluginID) {
                Button(localized("Check for Update")) { updates.checkForUpdate(preset.pluginID) }
            }
            Divider()
            Button(localized("Remove…"), action: onRemove)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(preset.localizedAccessibilityLabel)
        .accessibilityHint(help)
        .accessibilityAction(named: localized("Add \(preset.name) to selected Slot"), onFill)
    }

    private var versionText: some View {
        let base = Text(version).fontWeight(.medium).foregroundColor(SwiftUIHostStyle.Chrome.tertiary)
        guard let updates, updates.status(for: preset.pluginID) == .available,
              let next = updates.availableVersion(for: preset.pluginID) else { return base.lineLimit(1).hostFont(size: 12) }
        return (base + Text(" → ").fontWeight(.medium).foregroundColor(SwiftUIHostStyle.Chrome.tertiary)
            + Text(next).fontWeight(.semibold).foregroundColor(.accentColor)).lineLimit(1).hostFont(size: 12)
    }
}

/// A white capsule with a hairline: Configure.
struct PanelOutlineButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .hostFont(size: 12, weight: .semibold)
            .foregroundStyle(SwiftUIHostStyle.Chrome.label)
            .lineLimit(1)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(Capsule().fill(SwiftUIHostStyle.Chrome.glass(1))
                .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.08), radius: 2, y: 1)
                .overlay(Capsule().strokeBorder(SwiftUIHostStyle.Chrome.line(configuration.isPressed ? 0.16 : 0.08), lineWidth: 0.5)))
            .opacity(isEnabled ? 1 : 0.45)
            .fixedSize()
    }
}

/// A 26-point round icon button inside the Plugins panel.
struct PanelIconButton: View {
    let icon: PhosphorIcon
    let label: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Phosphor(icon, size: 15)
                .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(SwiftUIHostStyle.Chrome.well(isHovered ? 0.08 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(label)
    }
}

/// The boards' capsule buttons: the accent gradient when prominent, a quiet
/// well otherwise.
struct PanelPillButtonStyle: ButtonStyle {
    var prominent: Bool
    var height: CGFloat = 26
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .hostFont(size: height < 24 ? 11.5 : 12, weight: .semibold)
            .lineLimit(1)
            .foregroundStyle(prominent ? Color.white : SwiftUIHostStyle.Chrome.label)
            .padding(.horizontal, height < 24 ? 10 : 12)
            .frame(height: height)
            .background {
                if prominent {
                    Capsule().fill(SwiftUIHostStyle.accentGradient)
                        .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .clear],
                                                                       startPoint: .top, endPoint: .center), lineWidth: 1))
                        .shadow(color: SwiftUIHostStyle.accentShadow.opacity(0.30), radius: 1.5, y: 1)
                } else {
                    Capsule().fill(SwiftUIHostStyle.Chrome.well(configuration.isPressed ? 0.14 : 0.08))
                }
            }
            .brightness(configuration.isPressed && prominent ? -0.06 : 0)
            .opacity(isEnabled ? 1 : 0.45)
            .fixedSize()
    }
}

extension View {
    /// A Plugins panel section label: 11-point uppercase, tracked.
    func panelSectionLabel(color: Color = SwiftUIHostStyle.Chrome.tertiary) -> some View {
        self.hostFont(size: 11, weight: .semibold)
            .tracking(0.66)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}

/// A Menu Item Icon in SwiftUI, as the Library shows it: the system symbol,
/// or the package picture read from the installed package, its dark picture
/// in a Dark appearance and tinted by the foreground style when a template.
struct MenuItemIconImage: View {
    let icon: MenuItemIcon
    /// The square a picture is fitted into; a symbol takes the font size.
    var side: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let picture = icon.picture,
           let image = NSImage(contentsOf: (colorScheme == .dark ? picture.darkURL : nil) ?? picture.url),
           image.size.width > 0, image.size.height > 0 {
            // A Picker's menu ignores the modifiers below and draws the image
            // at its own size, so the image itself is fitted into `side`.
            let _ = (image.size = Self.fitted(image.size, into: side))
            Image(nsImage: image)
                .renderingMode(picture.isTemplate ? .template : .original)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: side, height: side)
        } else {
            Image(systemName: icon.drawable.symbolName)
        }
    }

    static func fitted(_ size: NSSize, into side: CGFloat) -> NSSize {
        let scale = side / max(size.width, size.height)
        return NSSize(width: size.width * scale, height: size.height * scale)
    }
}
