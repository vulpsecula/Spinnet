import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

enum PluginCheckout {
    private static let directory = TestRepository.root.deletingLastPathComponent()
        .appendingPathComponent("SpinnetPlugins/Plugins", isDirectory: true)

    static func packages() throws -> [PluginPackage] {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: directory.path),
                          "No SpinnetPlugins checkout beside this repository")
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "spinnetplugin" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertFalse(urls.isEmpty, "No Plugin packages in \(directory.path)")
        return try urls.map { try PluginManifestLoader.load(packageAt: $0) }
    }

    static func forSnapshotsAndProbes() throws -> [PluginPackage] {
        if FileManager.default.fileExists(atPath: directory.path) { return try packages() }
        return try OfficialPluginFixtures.all()
    }
}

@MainActor
struct SettingsBoardFixture {
    private static let order = [
        "com.spinnet.builtin.screenshot", "com.spinnet.clipboard-history", "com.spinnet.window-position",
        "com.spinnet.external.spotify", "com.spinnet.coffee", "com.spinnet.translator", "com.spinnet.homebrew",
        "com.spinnet.system-monitor", "com.spinnet.smart-jump"
    ]
    let editor: HostConfigurationEditor
    let homebrew: PluginPackage

    init(packages: [PluginPackage]) throws {
        let registry = PluginRegistry()
        for id in Self.order {
            let package = try XCTUnwrap(packages.first { $0.manifest.id.rawValue == id }, "Missing \(id)")
            try registry.register(package)
        }
        homebrew = try XCTUnwrap(registry.package(for: PluginID("com.spinnet.homebrew")))
        let menu = try MenuConfiguration(slots: Array(repeating: .empty, count: 8))
        editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(actions: [], menu: menu))
    }

    func placePresets(in model: SettingsWindowModel) {
        for (index, id) in Self.order.prefix(8).enumerated() where id != "com.spinnet.external.spotify" {
            _ = model.menuEditor.placePreset(pluginID: id, at: index)
            if model.menuEditor.editingMenuIndex != nil { model.menuEditor.cancelPresetSetup() }
        }
    }
}
