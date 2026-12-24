import SpinnetTestSupport
import SpinnetCore
import XCTest
@testable import SpinnetHost

/// A Refused Plugin is still the user's. A launch keeps its access decisions
/// for the Host that can run it, unlike those of a Plugin that is gone, and
/// the Library lists it with the reason, removes it as it removes any Plugin,
/// and never offers it for the Menu.
final class RefusedPluginLaunchTests: XCTestCase {
    private static let probe = TestRepository.tests
        .appendingPathComponent("Fixtures/CandidateProbe.spinnetplugin", isDirectory: true)
    private static let probeID = PluginID("com.example.candidate-probe")
    private static let reason = ConfigurationError.invalidManifest(PluginManifest.compatibilityMigrationMessage).localizedDescription

    private var directory: URL!
    private let grants = PluginCapabilityGrantStore()

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func installer(_ registry: PluginRegistry, storage: PluginStorage? = nil) -> PluginInstallationStore {
        PluginInstallationStore(directory: directory.appendingPathComponent("Plugins"), registry: registry,
                                grants: grants, persistGrants: {}, storage: storage)
    }

    /// Reproduce bytes an older Host installed. Current admission must
    /// refuse them; no historical execution mode is needed to set up the test.
    private func launchRefusingTheProbe(storage: PluginStorage? = nil) throws -> PluginRegistry {
        let installed = directory.appendingPathComponent("Plugins")
        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.probe, to: installed.appendingPathComponent("probe.spinnetplugin"))
        try JSONEncoder().encode([Self.probeID.rawValue: "probe.spinnetplugin"])
            .write(to: installed.appendingPathComponent("installed.json"))
        let registry = PluginRegistry(grantStore: grants)
        try installer(registry, storage: storage).restore()
        return registry
    }

    /// Decode only the executable Command for a saved Action. The historical
    /// package itself is never passed off as a current runnable manifest.
    private func savedCommand() throws -> CommandDeclaration {
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with:
            Data(contentsOf: Self.probe.appendingPathComponent("manifest.json"))) as? [String: Any])
        let commands = try XCTUnwrap(raw["commands"] as? [[String: Any]])
        return try JSONDecoder().decode(CommandDeclaration.self, from: JSONSerialization.data(withJSONObject: commands[0]))
    }

    /// The Library over `registry`, with the probe's Command in Slot 1 and an
    /// empty Slot 2, removing and installing through the real store.
    private func library(over registry: PluginRegistry, storage: PluginStorage? = nil) throws -> MenuEditorModel {
        let action = try ActionConfiguration(id: ActionID("probe-action"), pluginID: Self.probeID,
                                             command: savedCommand(), input: .null)
        let configuration = try HostConfiguration(actions: [action], menu: MenuConfiguration(slots: [
            MenuSlotConfiguration(item: try MenuItemConfiguration(primaryActionID: action.id)), .empty
        ]))
        let model = MenuEditorModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration))
        let store = installer(registry, storage: storage)
        model.removePlugin = { try store.uninstall($0, keepingData: $1); return nil }
        model.keptData = { _ in PluginKeptData(hasSettings: true) }
        model.reviewPluginInstallation = { try store.review($0) }
        model.installPlugin = { try store.install(from: $0) }
        return model
    }

    func testDecisionsOfARefusedPluginSurviveTheLaunchAndThoseOfAGoneOneDoNot() throws {
        let gone = PluginID("com.example.gone")
        let registry = try launchRefusingTheProbe()
        for pluginID in [Self.probeID, gone] {
            grants.setDecision(.granted, for: pluginID, pluginVersion: "1.0.0", capability: .readSelectedText)
        }

        StoredDataMigration.reconcileCapabilityGrants(grants, with: registry.manifests(),
                                                      keeping: registry.refusedPlugins().map(\.id))

        XCTAssertEqual(registry.refusedPlugins().map(\.id), [Self.probeID])
        XCTAssertEqual(grants.decision(for: Self.probeID, pluginVersion: "1.0.0", capability: .readSelectedText),
                       .granted)
        XCTAssertEqual(grants.decision(for: gone, pluginVersion: "1.0.0", capability: .readSelectedText),
                       .notDetermined)
    }

    func testTheLibraryListsARefusedPluginWithItsReasonButNeverOffersItForTheMenu() throws {
        let model = try library(over: try launchRefusingTheProbe())

        let listed = model.libraryRefusedPlugins(matching: "")
        XCTAssertEqual(listed.map(\.id), [Self.probeID])
        XCTAssertEqual(listed.first?.reason, Self.reason)
        XCTAssertEqual(model.libraryRefusedPlugins(matching: "probe").map(\.id), [Self.probeID])
        XCTAssertTrue(model.libraryRefusedPlugins(matching: "no such plugin").isEmpty)

        XCTAssertFalse(model.libraryPresets(matching: "").contains { $0.pluginID == Self.probeID })
        XCTAssertFalse(model.placePreset(pluginID: Self.probeID.rawValue, at: 1))
        XCTAssertNil(model.editor.configuration.menu.slots[1].item, "Nothing reaches the Menu")
    }

    /// Removing it is Plugin Removal: decisions forgotten, Plugin Storage
    /// deleted, the installed copy gone, and its Menu Item kept, unavailable
    /// now as a removed Plugin's is.
    func testRemovingARefusedPluginFromTheLibraryIsPluginRemoval() throws {
        let storage = PluginStorage(directory: directory.appendingPathComponent("Storage"))
        let registry = try launchRefusingTheProbe(storage: storage)
        _ = try storage.answer(.setStorageValue, input: .object(["key": .string("runs"), "value": .number(3)]),
                               for: Self.probeID)
        grants.setDecision(.granted, for: Self.probeID, pluginVersion: "1.0.0", capability: .readSelectedText)
        let model = try library(over: registry, storage: storage)
        let undo = HostUndoPresenter()
        model.undo = undo
        let menuBefore = model.editor.configuration.menu
        XCTAssertEqual(model.menuSlots[0].item?.primaryAction.availability,
                       .unavailable(.pluginRefused(Self.reason)))

        model.requestPluginRemoval(try XCTUnwrap(model.libraryRefusedPlugins(matching: "").first))
        XCTAssertEqual(model.removalTitle, "Remove Candidate Probe?")
        XCTAssertEqual(model.removalConsequence, "Slot 1 becomes unavailable")
        model.confirmPluginRemoval(keepingData: false)

        XCTAssertNil(model.pluginPendingRemoval)
        XCTAssertTrue(model.libraryRefusedPlugins(matching: "").isEmpty)
        XCTAssertTrue(registry.refusedPlugins().isEmpty)
        XCTAssertTrue(grants.allGrants.allSatisfy { $0.pluginID != Self.probeID })
        XCTAssertEqual(try storage.answer(.listStorageKeys, input: .null, for: Self.probeID), .array([]))
        XCTAssertEqual(model.editor.configuration.menu, menuBefore)
        XCTAssertEqual(model.menuSlots[0].item?.primaryAction.availability, .unavailable(.pluginMissing))
        XCTAssertEqual(undo.shown?.title, "Candidate Probe removed")
        XCTAssertEqual(undo.shown?.detail, "Slot 1 is unavailable")
    }

    /// A package whose manifest cannot be read has only its ID to go by.
    func testARefusedPluginWithoutAReadableManifestIsNamedByItsID() throws {
        let registry = PluginRegistry()
        registry.recordRefused(RefusedPlugin(id: Self.probeID, manifest: nil, reason: "The manifest is damaged."))
        let model = try library(over: registry)
        let refused = try XCTUnwrap(model.libraryRefusedPlugins(matching: "candidate-probe").first)

        XCTAssertEqual(refused.libraryName, "com.example.candidate-probe")
        XCTAssertEqual(refused.libraryAccessibilityLabel,
                       "com.example.candidate-probe, refused: The manifest is damaged.")
        model.requestPluginRemoval(refused)
        XCTAssertEqual(model.removalTitle, "Remove com.example.candidate-probe?")
    }

    func testARefusedPluginIsReadToVoiceOverWithItsReason() throws {
        let model = try library(over: try launchRefusingTheProbe())
        let refused = try XCTUnwrap(model.libraryRefusedPlugins(matching: "").first)

        XCTAssertEqual(refused.libraryName, "Candidate Probe")
        XCTAssertEqual(refused.libraryAccessibilityLabel, "Candidate Probe, refused: \(Self.reason)")
    }

    /// Installing a copy the Host accepts over a Refused Plugin is silent.
    func testInstallingAFixedCopyOverARefusedPluginIsSilent() throws {
        let model = try library(over: try launchRefusingTheProbe())
        let fixed = directory.appendingPathComponent("Fixed/CandidateProbe.spinnetplugin")
        try FileManager.default.createDirectory(at: fixed.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.probe, to: fixed)
        var manifest = try XCTUnwrap(JSONSerialization.jsonObject(
            with: Data(contentsOf: fixed.appendingPathComponent("manifest.json"))) as? [String: Any])
        manifest["candidate_contracts"] = nil
        manifest["api_level"] = nil
        manifest["engines"] = ["spinnet": "^1.0.0"]
        manifest["version"] = "1.1.0"
        try JSONSerialization.data(withJSONObject: manifest).write(to: fixed.appendingPathComponent("manifest.json"))

        model.installPluginPackage(at: fixed)

        XCTAssertNil(model.installationResult)
        XCTAssertNil(model.pendingInstallation)
        XCTAssertTrue(model.libraryRefusedPlugins(matching: "").isEmpty)
        XCTAssertTrue(model.libraryPresets(matching: "").contains { $0.pluginID == Self.probeID })
    }
}

extension RefusedPluginLaunchTests {
    func testRetiredAppInterfaceIsRefusedAndReplacementKeepsIndependentGrantsAndStorage() throws {
        let package = try OfficialPluginFixtures.named("Bob")
        let old = TestRepository.tests.appendingPathComponent("Fixtures/HostPlugins/retired-bob-manifest.json")
        let installed = directory.appendingPathComponent("Plugins")
        let oldPackage = installed.appendingPathComponent("old.spinnetplugin")
        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: package.rootURL, to: oldPackage)
        try Data(contentsOf: old).write(to: oldPackage.appendingPathComponent("manifest.json"))
        try JSONEncoder().encode([package.manifest.id.rawValue: "old.spinnetplugin"])
            .write(to: installed.appendingPathComponent("installed.json"))
        try StoredDataMigration.restoreCapabilityGrants(from: Data(contentsOf: TestRepository.tests
            .appendingPathComponent("RegressionBaseline/capability-grants.json")), into: grants)
        let registry = PluginRegistry(grantStore: grants)
        let storage = PluginStorage(directory: directory.appendingPathComponent("Storage"))
        _ = try storage.answer(.setStorageValue, input: .object(["key": .string("fixture"), "value": .number(42)]), for: package.manifest.id)
        let store = installer(registry, storage: storage)
        try store.restore()
        let refused = try XCTUnwrap(registry.refusedPlugin(package.manifest.id))
        XCTAssertNil(refused.manifest)
        XCTAssertEqual(refused.installedVersion, package.manifest.version)
        XCTAssertEqual(refused.reason, AppScriptDeclaration.retiredScopeReason)
        XCTAssertEqual(refused.localizedReason, localized("This version no longer works with Spinnet. Install its current version from the Marketplace."))
        XCTAssertEqual(refused.libraryName, "Bob", "The old declaration still names it")

        // Without an update of its own, the Marketplace is where the user
        // gets the current version, so it offers Install there.
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SpinnetHostTests.Refused.\(UUID().uuidString)"))
        let settings = try SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty]))),
                                           metadata: .current, defaults: defaults)
        let published = PublishedPlugin(id: package.manifest.id, releaseTitle: "Bob", version: package.manifest.version)
        XCTAssertEqual(settings.pluginRepositories.state(for: published), .available)

        let review = try store.review(package.rootURL)
        XCTAssertEqual(review.requestedAccess, [.controlExternalApp])
        try store.install(from: package.rootURL)
        XCTAssertNil(registry.refusedPlugin(package.manifest.id))
        XCTAssertEqual(settings.pluginRepositories.state(for: published), .installed)
        XCTAssertEqual(grants.decision(for: package.manifest.id, pluginVersion: package.manifest.version,
                                       capability: .controlExternalApp, scope: package.manifest.scope(for: .controlExternalApp)), .notDetermined)
        XCTAssertEqual(grants.decision(for: package.manifest.id, pluginVersion: package.manifest.version,
                                       capability: .readSelectedText, scope: package.manifest.scope(for: .readSelectedText)), .granted)
        XCTAssertEqual(grants.decision(for: package.manifest.id, pluginVersion: package.manifest.version,
                                       capability: .readCurrentClipboard, scope: package.manifest.scope(for: .readCurrentClipboard)), .denied)
        XCTAssertEqual(try storage.answer(.getStorageValue, input: .string("fixture"), for: package.manifest.id), .number(42))
    }
}
