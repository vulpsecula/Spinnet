import Foundation

public struct InstalledPlugins {
    private let registry: PluginRegistry
    private let packages: [PluginID: PluginPackage]
    private let refused: [PluginID: RefusedPlugin]
    private let resourceAvailability: ((ActionConfiguration) -> ActionUnavailableReason?)?

    public init(
        registry: PluginRegistry,
        resourceAvailability: ((ActionConfiguration) -> ActionUnavailableReason?)? = nil
    ) {
        self.registry = registry
        (packages, refused) = registry.installed()
        self.resourceAvailability = resourceAvailability
    }

    public func manifest(_ pluginID: PluginID) -> PluginManifest? {
        packages[pluginID]?.manifest
    }

    public func installed(_ pluginID: PluginID) -> InstalledPlugin? {
        manifest(pluginID).map(InstalledPlugin.init) ?? refused[pluginID]?.installed
    }

    public var allInstalled: [InstalledPlugin] {
        manifests.map(InstalledPlugin.init) + refusedPlugins.compactMap(\.installed)
    }

    public func packageRoot(_ pluginID: PluginID) -> URL? {
        packages[pluginID]?.rootURL
    }

    public func presetName(_ pluginID: PluginID) -> String? {
        manifest(pluginID)?.name
    }

    public func pluginIcon(_ pluginID: PluginID) -> IconDeclaration? {
        manifest(pluginID)?.icon
    }

    public func isInstalled(_ pluginID: PluginID) -> Bool {
        packages[pluginID] != nil || refused[pluginID] != nil
    }

    public var isEmpty: Bool {
        packages.isEmpty && refused.isEmpty
    }

    public var manifests: [PluginManifest] {
        packages.values.map(\.manifest).sorted { $0.id.rawValue < $1.id.rawValue }
    }

    public var refusedPlugins: [RefusedPlugin] {
        refused.values.sorted { $0.id.rawValue < $1.id.rawValue }
    }

    public var menuItemPresets: [MenuItemPreset] {
        registry.menuItemPresets()
    }

    public var libraryTags: Set<PluginTag> {
        Set(registry.installed().packages.values.lazy.filter(\.isVisibleInLibrary).flatMap { $0.manifest.vocabularyTags })
    }

    public func menuItemPreset(_ pluginID: PluginID) -> MenuItemPreset? {
        registry.menuItemPreset(for: pluginID)
    }

    public func command(for action: ActionConfiguration) -> CommandDeclaration? {
        manifest(action.pluginID)?.command(action.commandID)
    }

    public func title(of action: ActionConfiguration) -> String {
        manifest(action.pluginID)?.title(of: action) ?? action.title
    }

    public func commandIcon(for action: ActionConfiguration) -> IconDeclaration? {
        command(for: action)?.icon
    }

    public func availability(of action: ActionConfiguration) -> ActionAvailability {
        registry.availability(for: action, resourceAvailability: resourceAvailability)
    }
}
