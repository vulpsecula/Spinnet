import Foundation
import SpinnetCore
@testable import SpinnetHost

extension MenuItemIcon {
    /// What a Menu Item shows whose Primary Action runs another Command than
    /// its Preset's default, through an installed Plugin declaring the icons.
    static func resolve(ownIcon: String? = nil, commandIcon: IconDeclaration? = nil, pluginIcon: IconDeclaration?,
                        primaryAvailability: ActionAvailability) -> MenuItemIcon {
        let id = PluginID("com.example.resolved")
        let commands = [("default", nil), ("chosen", commandIcon)].map { name, icon in
            CommandDeclaration(id: CommandID(name), title: name, execution: .javascript, isConfigurable: false,
                               script: "run.js", icon: icon)
        }
        let registry = PluginRegistry()
        let manifest = try! PluginManifest(id: id, name: "Resolved", version: "1.0.0", icon: pluginIcon, commands: commands,
                                           preset: MenuItemPresetDeclaration(readiness: .readyToUse, isConfigurable: false))
        try! registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/Resolved.spinnetplugin"), manifest: manifest))
        return resolve(ownIcon: ownIcon, primary: CommandID("chosen"), input: .null, of: id,
                       in: InstalledPlugins(registry: registry), availability: primaryAvailability)
    }
}
