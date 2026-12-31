import AppKit
import SpinnetCore

struct EditorMenuSlot: Identifiable, Equatable {
    let id: UUID
    let presentation: MenuSlotPresentation
}

struct MenuActionPresentation: Equatable {
    let actionID: ActionID
    let title: String
    let availability: ActionAvailability
    var explanation: String? = nil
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

    var toolTip: String {
        guard let explanation else { return accessibilityLabel }
        guard let reason = availability.reason else { return explanation }
        return localized("Unavailable: \(reason.localizedDescription)\n\(explanation)")
    }
}

struct MenuItemIcon: Equatable, Hashable {
    let symbolName: String
    let picture: Picture?
    private(set) var lucide: LucideIcon?
    /// Nil for a full-colour picture, which is shown as it is.
    private(set) var color: MenuItemIconColor?

    struct Picture: Equatable, Hashable {
        let url: URL
        let darkURL: URL?
        let isTemplate: Bool
        var isFinderIcon = false
        var revision: Date?
    }

    static let neutral = MenuItemIcon(symbolName: "puzzlepiece.extension")

    static func resolve(
        ownIcon: MenuItemOwnIcon?,
        iconColor: MenuItemIconColor? = nil,
        primary action: ActionConfiguration?,
        in plugins: InstalledPlugins,
        availability: ActionAvailability
    ) -> MenuItemIcon {
        resolve(ownIcon: ownIcon, iconColor: iconColor, primary: action?.commandID, input: action?.input ?? .null, of: action?.pluginID,
                in: plugins, availability: availability)
    }

    static func resolve(
        ownIcon: MenuItemOwnIcon? = nil,
        iconColor: MenuItemIconColor? = nil,
        primary commandID: CommandID?,
        input: JSONValue,
        of pluginID: PluginID?,
        in plugins: InstalledPlugins,
        availability: ActionAvailability
    ) -> MenuItemIcon {
        (ownIcon.flatMap(MenuItemIcon.init(ownIcon:))
            ?? defaultIcon(primary: commandID, input: input, of: pluginID, in: plugins, availability: availability))
            .colored(iconColor)
    }

    private static func defaultIcon(
        primary commandID: CommandID?,
        input: JSONValue,
        of pluginID: PluginID?,
        in plugins: InstalledPlugins,
        availability: ActionAvailability
    ) -> MenuItemIcon {
        guard let (manifest, root) = declaring(pluginID, in: plugins, availability: availability) else { return .neutral }
        let command = commandID.flatMap(manifest.command)
        if let command, let target = MenuItemIcon(targetOf: command, input: input) { return target }
        guard manifest.representedApp == nil, command?.id != manifest.defaultPrimaryCommand?.id,
              let declared = command?.icon else { return MenuItemIcon(manifest: manifest, packageRoot: root) }
        return MenuItemIcon(declaration: declared, packageRoot: root)
    }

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

    private static func declaring(_ pluginID: PluginID?, in plugins: InstalledPlugins,
                                  availability: ActionAvailability) -> (PluginManifest, URL?)? {
        switch availability.reason {
        case .pluginMissing?, .pluginRefused?, .commandMissing?: return nil
        default: return pluginID.flatMap { id in plugins.manifest(id).map { ($0, plugins.packageRoot(id)) } }
        }
    }

    private init?(targetOf command: CommandDeclaration, input: JSONValue) {
        guard command.icon == nil, let target = ActionTarget(command: command, input: input) else { return nil }
        self.init(target: target)
    }

    private init?(target: ActionTarget) {
        switch target {
        case .path(let url): self.init(finderIconOf: url)
        case .app(let bundleID): self.init(app: bundleID)
        case .website(let url):
            guard let icon = WebsiteIcons.current?.icon(for: url) else { return nil }
            self.init(picture: Picture(url: icon, darkURL: nil, isTemplate: false))
        }
    }

    struct Offer: Equatable {
        let title: String
        let icon: MenuItemIcon
    }

    /// The pictures a Menu Item brings with it: the icon of what its Primary
    /// Action opens and of the App its Plugin stands for.
    static func offers(primary commandID: CommandID?, input: JSONValue, manifest: PluginManifest) -> [Offer] {
        let target = commandID.flatMap(manifest.command).flatMap { ActionTarget(command: $0, input: input) }
        let app = manifest.representedApp.map(ActionTarget.app)
        return [app, target].compactMap { $0 }.reduce(into: []) { offers, target in
            guard let icon = MenuItemIcon(target: target), !offers.contains(where: { $0.icon == icon }) else { return }
            var title = target.displayName ?? ""
            if case .website = target { title = localized("Website") }
            offers.append(Offer(title: title, icon: icon))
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

    init(manifest: PluginManifest, packageRoot: URL?) {
        self.init(declaration: manifest.identityIcon, representedApp: manifest.representedApp, packageRoot: packageRoot)
    }

    init(preset: MenuItemPreset) {
        self.init(declaration: preset.icon, representedApp: preset.representedApp, packageRoot: preset.packageRoot)
    }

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

    /// Nil for a picture whose file is gone, so the default icon shows instead.
    init?(ownIcon: MenuItemOwnIcon) {
        switch ownIcon {
        case .symbol(let name):
            self.init(symbolName: name)
        case .lucide(let name):
            guard let icon = LucideLibrary.icon(named: name) else { return nil }
            self.init(lucide: icon)
        case .picture(let name):
            guard let url = MenuItemIconPictures.current?.url(of: name) else { return nil }
            self.init(picture: Picture(url: url, darkURL: nil, isTemplate: false))
        }
    }

    init(symbolName: String) {
        self.symbolName = symbolName
        self.picture = nil
    }

    init(lucide: LucideIcon) {
        self.init(symbolName: Self.neutral.symbolName)
        self.lucide = lucide
    }

    var isSingleColour: Bool { picture?.isTemplate ?? true }

    func colored(_ color: MenuItemIconColor?) -> MenuItemIcon {
        var icon = self
        icon.color = isSingleColour ? color : nil
        return icon
    }

    init(picture: Picture) {
        self.symbolName = Self.neutral.symbolName
        self.picture = picture
    }

    var drawable: MenuItemIcon {
        PackagePictures.hasSymbol(symbolName) ? self : Self.neutral.colored(color)
    }

    func menuImage(side: CGFloat, appearance: NSAppearance) -> NSImage? {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if let picture, let source = PackagePictures.image(of: picture, isDark: isDark),
           source.size.width > 0, source.size.height > 0 {
            let image = RadialMenuView.pictureImage(source, side: side, tint: nil, opacity: 1)
            image.isTemplate = picture.isTemplate
            return image
        }
        if let lucide { return lucide.image(size: side) }
        let image = NSImage(systemSymbolName: drawable.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: side * 0.8, weight: .regular))
        image?.isTemplate = true
        return image
    }
}

extension ActionTarget {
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
    let defaultTitle: String?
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

enum SlotAppOverrideState: Equatable {
    case inherited
    case overridden
    case added
}

struct MenuSlotPresentation: Equatable {
    let configuration: MenuSlotConfiguration
    let item: MenuItemPresentation?
    var appOverride: SlotAppOverrideState? = nil

    var isInherited: Bool { appOverride == .inherited }
    var isAppSpecific: Bool { appOverride == .overridden || appOverride == .added }

    var isEmpty: Bool { item == nil }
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
