import AppKit
import SpinnetCore

/// Session-stable identity travels with the complete editor Slot presentation.
struct EditorMenuSlot: Identifiable, Equatable {
    let id: UUID
    let presentation: MenuSlotPresentation
}

struct MenuActionPresentation: Equatable {
    let actionID: ActionID
    let title: String
    let availability: ActionAvailability
    /// What the Action's Command does, from its Plugin's `description`.
    var explanation: String? = nil
    /// The Action's own icon, as `MenuItemIcon.resolve(command:)` gives it: shown for an Alternate Action in the Alternate
    /// Ring and for every Action in the runtime Actions menu.
    var icon: MenuItemIcon = .neutral

    var isAvailable: Bool { availability.isAvailable }

    var displayTitle: String {
        guard let reason = availability.reason else { return title }
        return localized("\(title) (Unavailable: \(reason.localizedDescription))")
    }

    var accessibilityLabel: String {
        guard let reason = availability.reason else { return title }
        return localized("\(title), unavailable: \(reason.localizedDescription)")
    }

    /// Why an Action is unavailable comes first, then what it does. The title
    /// is already the menu item's text, so it is repeated only when there is
    /// nothing else to say.
    var toolTip: String {
        guard let explanation else { return accessibilityLabel }
        guard let reason = availability.reason else { return explanation }
        return localized("Unavailable: \(reason.localizedDescription)\n\(explanation)")
    }
}

/// The icon a Menu Item, an Action or a Plugin shows. The Host resolves it
/// here for every surface, so the Library, the Menu Editor, the Configuration
/// Sheet and the radial Menu show the same one.
struct MenuItemIcon: Equatable, Hashable {
    /// A system symbol name. For a picture, the neutral symbol the Menu
    /// draws should the picture be gone when it draws.
    let symbolName: String
    /// The picture, read from disk when the Menu draws it; nil for a system
    /// symbol.
    let picture: Picture?

    /// A picture's files: in the installed package, a website's kept icon,
    /// or anything Finder shows an icon for.
    struct Picture: Equatable, Hashable {
        let url: URL
        /// Drawn in a Dark appearance instead of `url`, when given.
        let darkURL: URL?
        /// Tinted like a system symbol.
        let isTemplate: Bool
        /// The picture is the icon Finder shows for `url`, not its contents.
        var isFinderIcon = false
        /// When `url` last took another Finder icon, as far as it tells.
        var revision: Date?
    }

    /// The neutral Host symbol shown when there is no Plugin Icon to show,
    /// so the ring never has a gap.
    static let neutral = MenuItemIcon(symbolName: "puzzlepiece.extension")

    /// What a Menu Item with `ownIcon` shows. The user's icon is saved with
    /// the Menu Item, so it shows whatever the Plugin's state. Without one,
    /// it is the icon of what the Primary Action opens, else the icon the
    /// Library shows for the Plugin. Only a Menu Item the user gave another
    /// Primary Action than the Preset's shows that Command's icon, and never
    /// for a Plugin that stands for an App.
    static func resolve(
        ownIcon: String?,
        primary action: ActionConfiguration?,
        in plugins: InstalledPlugins,
        availability: ActionAvailability
    ) -> MenuItemIcon {
        resolve(ownIcon: ownIcon, primary: action?.commandID, input: action?.input ?? .null, of: action?.pluginID,
                in: plugins, availability: availability)
    }

    static func resolve(
        ownIcon: String? = nil,
        primary commandID: CommandID?,
        input: JSONValue,
        of pluginID: PluginID?,
        in plugins: InstalledPlugins,
        availability: ActionAvailability
    ) -> MenuItemIcon {
        if let ownIcon { return MenuItemIcon(symbolName: ownIcon) }
        guard let (manifest, root) = declaring(pluginID, in: plugins, availability: availability) else { return .neutral }
        let command = commandID.flatMap(manifest.command)
        if let command, let target = MenuItemIcon(targetOf: command, input: input) { return target }
        guard manifest.representedApp == nil, command?.id != manifest.defaultPrimaryCommand?.id,
              let declared = command?.icon else { return MenuItemIcon(manifest: manifest, packageRoot: root) }
        return MenuItemIcon(declaration: declared, packageRoot: root)
    }

    /// What one Action shows beside the others of its Menu Item, in the
    /// Alternate Ring, the runtime Actions menu and the Configuration Sheet:
    /// its Command Icon, else the icon of what it opens, else the Plugin's.
    static func resolve(
        command commandID: CommandID?,
        input: JSONValue,
        of pluginID: PluginID?,
        in plugins: InstalledPlugins,
        availability: ActionAvailability
    ) -> MenuItemIcon {
        guard let (manifest, root) = declaring(pluginID, in: plugins, availability: availability) else { return .neutral }
        let command = commandID.flatMap(manifest.command)
        if let declared = command?.icon { return MenuItemIcon(declaration: declared, packageRoot: root) }
        return command.flatMap { MenuItemIcon(targetOf: $0, input: input) } ?? MenuItemIcon(manifest: manifest, packageRoot: root)
    }

    /// The Plugin an icon is taken from. One that is removed or refused, or
    /// whose Command is gone, gives none: the Host keeps no copy of a
    /// Plugin's icons, and the neutral symbol shows instead.
    private static func declaring(_ pluginID: PluginID?, in plugins: InstalledPlugins,
                                  availability: ActionAvailability) -> (PluginManifest, URL?)? {
        switch availability.reason {
        case .pluginMissing?, .pluginRefused?, .commandMissing?: return nil
        default: return pluginID.flatMap { id in plugins.manifest(id).map { ($0, plugins.packageRoot(id)) } }
        }
    }

    /// The icon of what `command` opens with `input`; nil when it opens
    /// nothing, the Command has an icon of its own, or there is none to show.
    private init?(targetOf command: CommandDeclaration, input: JSONValue) {
        guard command.icon == nil else { return nil }
        switch ActionTarget(command: command, input: input) {
        case .path(let url)?: self.init(finderIconOf: url)
        case .app(let bundleID)?: self.init(app: bundleID)
        case .website(let url)?:
            guard let icon = WebsiteIcons.current?.icon(for: url) else { return nil }
            self.init(picture: Picture(url: icon, darkURL: nil, isTemplate: false))
        case nil: return nil
        }
    }

    private init?(finderIconOf url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        self.init(picture: Picture(url: url, darkURL: nil, isTemplate: false, isFinderIcon: true,
                                   revision: PackagePictures.finderIconRevision(of: url)))
    }

    private init?(app bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        self.init(finderIconOf: url)
    }

    /// The icon that identifies a Plugin wherever it is named.
    init(manifest: PluginManifest, packageRoot: URL?) {
        self.init(declaration: manifest.identityIcon, representedApp: manifest.representedApp, packageRoot: packageRoot)
    }

    /// The icon the Library shows beside a Menu Item Preset.
    init(preset: MenuItemPreset) {
        self.init(declaration: preset.icon, representedApp: preset.representedApp, packageRoot: preset.packageRoot)
    }

    /// The icon of the installed `representedApp`, else the declared one.
    init(declaration: IconDeclaration?, representedApp: String?, packageRoot: URL?) {
        self = representedApp.flatMap(MenuItemIcon.init(app:)) ?? MenuItemIcon(declaration: declaration, packageRoot: packageRoot)
    }

    init(declaration: IconDeclaration?, packageRoot: URL?) {
        switch declaration {
        case .symbol(let name)?:
            self.init(symbolName: name)
        case .picture(let picture)? where packageRoot != nil:
            let root = packageRoot!
            self.init(picture: Picture(url: root.appendingPathComponent(picture.path),
                                       darkURL: picture.darkPath.map { root.appendingPathComponent($0) },
                                       isTemplate: picture.isTemplate))
        default:
            self = .neutral
        }
    }

    init(symbolName: String) {
        self.symbolName = symbolName
        self.picture = nil
    }

    init(picture: Picture) {
        self.symbolName = Self.neutral.symbolName
        self.picture = picture
    }

    /// This icon, or the neutral symbol when the running macOS lacks it.
    var drawable: MenuItemIcon {
        PackagePictures.hasSymbol(symbolName) ? self : .neutral
    }

    /// The icon as an AppKit menu item shows it, `side` points square: a
    /// symbol or template picture as a template image the menu tints, a
    /// full-colour picture as drawn, its dark picture in a Dark
    /// `appearance`. No accessibility description: VoiceOver reads the title.
    func menuImage(side: CGFloat, appearance: NSAppearance) -> NSImage? {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if let picture, let source = PackagePictures.image(of: picture, isDark: isDark),
           source.size.width > 0, source.size.height > 0 {
            let image = RadialMenuView.pictureImage(source, side: side, tint: nil, opacity: 1)
            image.isTemplate = picture.isTemplate
            return image
        }
        let image = NSImage(systemSymbolName: drawable.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: side * 0.8, weight: .regular))
        image?.isTemplate = true
        return image
    }
}

extension ActionTarget {
    /// What the user calls it: a file, folder or App as Finder names it, a
    /// website by its title, or by its domain until that is known. Nil for an
    /// App that is not installed and a link without a domain.
    var displayName: String? {
        switch self {
        case .path(let url):
            return ListedApp(at: url).name
        case .app(let bundleID):
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { ListedApp(at: $0).name }
        case .website(let url):
            if let title = WebsiteIcons.current?.title(for: url) { return title }
            guard let host = url.host, !host.isEmpty else { return nil }
            return host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }
}

extension InstalledPlugins {
    /// The name of what an Action opens, which it goes by when the user chose
    /// what that is: two Actions of one Command read the same otherwise. Nil
    /// for what the Plugin chose itself, which its own titles name.
    func targetName(_ commandID: CommandID, input: JSONValue, of pluginID: PluginID) -> String? {
        guard let manifest = manifest(pluginID), manifest.preset.defaultInputs[commandID] != input,
              let command = manifest.command(commandID) else { return nil }
        return ActionTarget(command: command, input: input)?.displayName
    }
}

struct MenuItemPresentation: Equatable {
    let configuration: MenuItemConfiguration
    let primaryAction: MenuActionPresentation
    let alternateActions: [MenuActionPresentation]
    /// The name used when the item has not supplied an explicit Alias: that
    /// of what the Primary Action opens, else the Menu Item Preset's. This stays separate from an Action's availability
    /// annotation so a missing resource cannot replace the Menu Item title.
    let defaultTitle: String?
    /// The Menu Item Icon drawn with the title. VoiceOver reads the title.
    let icon: MenuItemIcon

    var title: String { configuration.alias ?? defaultTitle ?? primaryAction.title }

    init(
        configuration: MenuItemConfiguration,
        primaryAction: MenuActionPresentation,
        alternateActions: [MenuActionPresentation],
        defaultTitle: String? = nil,
        icon: MenuItemIcon = .neutral
    ) {
        self.configuration = configuration
        self.primaryAction = primaryAction
        self.alternateActions = alternateActions
        self.defaultTitle = defaultTitle
        self.icon = icon
    }
}

/// How a Slot shown in the Menu Editor for an App relates to the default
/// Menu: showing the default's Menu Item, or the App's own override.
enum SlotAppOverrideState: Equatable {
    case inherited
    case overridden
}

struct MenuSlotPresentation: Equatable {
    let configuration: MenuSlotConfiguration
    let item: MenuItemPresentation?
    /// Set only while the Menu Editor edits an App; nil in the default Menu
    /// and in Runtime Mode.
    var appOverride: SlotAppOverrideState? = nil

    /// Shown in the inherited style: the default Menu's Menu Item, seen
    /// from an App that does not override the Slot.
    var isInherited: Bool { appOverride == .inherited }

    var isEmpty: Bool { item == nil }
    /// Uses the Menu Item's Alias when present; otherwise it uses its default
    /// title and falls back to the Primary Action title or the empty-state
    /// label.
    var title: String {
        item?.title ?? localized("Empty Slot")
    }

    static var empty: Self {
        Self(configuration: .empty, item: nil)
    }

    static func occupied(_ item: MenuItemPresentation) -> Self {
        Self(configuration: .occupied(item.configuration), item: item)
    }
}
