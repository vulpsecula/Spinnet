import Foundation
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

final class PluginLocalizationPresentationTests: XCTestCase {
    func testTheMenuUsesTheInstalledTitleAndFallsBackToTheStoredTitle() throws {
        let previousLocale = HostLocalization.locale
        let previousPreferences = PluginLanguage.preferences
        defer {
            HostLocalization.locale = previousLocale
            PluginLanguage.preferences = previousPreferences
        }
        let suite = "PluginLocalizationPresentationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["zh-Hans-CN"], forKey: InterfaceLanguageModel.appleLanguagesKey)
        HostLocalization.applyPreferredLanguage(from: defaults)
        XCTAssertEqual(PluginLanguage.preferences, ["zh-Hans-CN"])

        let fixture = TestRepository.root.appendingPathComponent("Tests/Fixtures/Localization.spinnetplugin")
        let english = try PluginManifestLoader.load(packageAt: fixture, languages: ["en"])
        let action = try ActionConfiguration(id: .init("saved"), pluginID: english.manifest.id,
                                            command: english.manifest.commands[0], input: .null)
        let configuration = try HostConfiguration(actions: [action],
            menu: MenuConfiguration(items: [MenuItemConfiguration(primaryActionID: action.id)]))
        let registry = PluginRegistry()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PluginInstallationStore(directory: root, registry: registry,
                                            grants: PluginCapabilityGrantStore(), persistGrants: {})
        let installed = try store.installAgreeing(from: fixture)
        XCTAssertEqual(installed.name, "问候")
        func item() throws -> MenuItemPresentation {
            try XCTUnwrap(MenuPresentationFactory.makeSlots(configuration: configuration,
                plugins: InstalledPlugins(registry: registry)).first?.item)
        }
        XCTAssertEqual(try item().primaryAction.title, "打招呼")
        XCTAssertEqual(try item().title, "问候")
        XCTAssertTrue(try item().primaryAction.isAvailable)
        let update = root.appendingPathComponent("Update.spinnetplugin")
        try FileManager.default.copyItem(at: fixture, to: update)
        let manifestURL = update.appendingPathComponent("manifest.json")
        var source = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        source["version"] = "1.1.0"
        try JSONSerialization.data(withJSONObject: source).write(to: manifestURL)
        try JSONEncoder().encode(["Greeting": "问候", "Say hello": "问好"])
            .write(to: update.appendingPathComponent("localizations/zh-Hans.json"))
        XCTAssertEqual(try store.installAgreeing(from: update).commands[0].title, "问好")
        XCTAssertEqual(try item().primaryAction.title, "问好")
        XCTAssertTrue(try item().primaryAction.isAvailable)
        registry.unregister(action.pluginID)
        XCTAssertEqual(try item().primaryAction.title, "Say hello")
        XCTAssertEqual(try item().title, "Say hello")
        XCTAssertFalse(try item().primaryAction.isAvailable)
    }
}
