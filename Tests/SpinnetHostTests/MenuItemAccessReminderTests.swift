import XCTest
import SpinnetCore
@testable import SpinnetHost

/// Adding a Menu Item whose Actions lack access adds it and then says so.
@MainActor
final class MenuItemAccessReminderTests: XCTestCase {
    private var accessibility = false
    private var denied: Set<String> = []

    private func settings(grants: PluginCapabilityGrantStore = .init()) throws -> SettingsWindowModel {
        let registry = PluginRegistry(grantStore: grants, externalAppExists: { _ in true })
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/access"), manifest: manifest))
        let empty = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty, .empty]))
        let model = SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: empty), metadata: .current,
            capabilityGrantStore: grants, accessibilityPermissionCheck: { [unowned self] in accessibility },
            mouseInputConflictCheck: { _ in [] })
        let denied = denied
        model.automationDenied = { denied.contains($0) }
        return model
    }

    private lazy var manifest = try! PluginManifestLoader.decode(Data("""
    {"engines":{"spinnet":"^1.0.0"},"protocol_version":"1.0","id":"test.access","name":"Notes","version":"1.0.0",
     "app_scripts":[{"id":"notes","file":"notes.applescript","bundle_id":"com.example.notes"}],
     "capabilities":["control_external_app","write_clipboard","read_selected_text"],
     "optional_capabilities":["write_clipboard"],
     "capability_scopes":[
      {"capability":"control_external_app","command_ids":["copy"],"data_types":[],"includes_existing_host_data":false,"https_hosts":[],"external_apps":[{"bundle_id":"com.example.notes","name":"Notes App","scripting":true}]},
      {"capability":"write_clipboard","command_ids":["copy"],"data_types":["text"],"includes_existing_host_data":false,"https_hosts":[],"external_apps":[]},
      {"capability":"read_selected_text","command_ids":["copy"],"data_types":["text"],"includes_existing_host_data":false,"https_hosts":[],"external_apps":[]}],
     "preset":{"readiness":"ready_to_use","is_configurable":false,"default_primary_command_id":"copy"},
     "commands":[{"id":"copy","title":"Copy","execution":"javascript","script":"main.js","is_configurable":false}]}
    """.utf8))

    private func grant(_ capabilities: [PluginCapability], in grants: PluginCapabilityGrantStore) {
        for capability in capabilities {
            grants.setDecision(.granted, for: manifest.id, pluginVersion: manifest.version, capability: capability,
                               scope: manifest.scope(for: capability))
        }
    }

    private func add(to model: SettingsWindowModel) -> MenuItemAccessReminder? {
        let reviewed = expectation(description: "Access reviewed")
        let subscription = model.$accessReminder.dropFirst(2).first().sink { _ in reviewed.fulfill() }
        XCTAssertTrue(model.menuEditor.placePreset(pluginID: manifest.id.rawValue, at: 0))
        XCTAssertNotNil(model.menuEditor.editedSlots[0].item)
        wait(for: [reviewed], timeout: 2)
        withExtendedLifetime(subscription) {}
        return model.accessReminder
    }

    func testEveryMissingAccessIsNamedAndLeadsToPluginPermissions() throws {
        denied = ["com.example.notes"]
        let model = try settings()
        let reminder = try XCTUnwrap(add(to: model))
        XCTAssertEqual(reminder.capabilities, [.controlExternalApp, .readSelectedText], "Optional access is asked for when used")
        XCTAssertEqual(reminder.systemPermissions, [.accessibility])
        XCTAssertEqual(reminder.automation, ["Notes App"])

        let presentations = SettingsPresentations(model: model, openURL: { _ in false }, openAccessibilitySettings: {})
        let alert = try XCTUnwrap(presentations.nextAlert)
        XCTAssertEqual(alert.title, "Notes Needs Permission")
        XCTAssertEqual(alert.message, """
        It is in the Menu, but some of its Actions cannot run until you allow:

        • \(PluginCapability.controlExternalApp.localizedTitle)
        • \(PluginCapability.readSelectedText.localizedTitle)
        • Accessibility
        • Control Notes App (macOS Automation)
        """)
        XCTAssertEqual(alert.buttons.map(\.title), ["Not Now", "Manage Permissions"])
        model.menuEditor.editingMenuIndex = 0
        XCTAssertNil(presentations.nextAlert, "The Configuration Sheet comes first")
        model.menuEditor.editingMenuIndex = nil
        presentations.performAlertAction("resolve-access")
        XCTAssertEqual(model.privacy.pluginSettingsManifest?.id, manifest.id)
        XCTAssertTrue(model.privacy.pluginSettingsShowPermissions)
        XCTAssertNil(presentations.nextAlert)
    }

    func testTheButtonFollowsWhatIsStillMissing() throws {
        let grants = PluginCapabilityGrantStore()
        grant([.controlExternalApp, .readSelectedText], in: grants)
        denied = ["com.example.notes"]
        let page = try settings(grants: grants)
        XCTAssertEqual(try XCTUnwrap(add(to: page)).alert.buttons.last?.title, "Open Privacy & Permissions")
        page.resolveAccessReminder { _ in XCTFail("Settings has this page"); return false }
        XCTAssertEqual(page.page, .privacyAndPermissions)

        accessibility = true
        let automation = try settings(grants: grants)
        XCTAssertEqual(try XCTUnwrap(add(to: automation)).alert.buttons.last?.title, "Open Automation Settings")
        var opened: URL?
        automation.resolveAccessReminder { opened = $0; return true }
        XCTAssertEqual(opened, MenuItemAccessReminder.automationSettingsURL)

        denied = []
        XCTAssertNil(add(to: try settings(grants: grants)), "Nothing is missing")
    }

    func testNotNowKeepsTheMenuItem() throws {
        let model = try settings()
        XCTAssertNotNil(add(to: model))
        SettingsPresentations(model: model, openURL: { _ in false }, openAccessibilitySettings: {}).performAlertAction("dismiss-access")
        XCTAssertNil(model.accessReminder)
        XCTAssertNotNil(model.menuEditor.editedSlots[0].item)
    }
}
