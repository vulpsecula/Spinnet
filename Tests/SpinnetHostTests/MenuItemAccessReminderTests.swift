import XCTest
import SpinnetCore
@testable import SpinnetHost

/// Adding a Menu Item whose Actions lack access adds it and then says so.
@MainActor
final class MenuItemAccessReminderTests: XCTestCase {
    private var accessibility = false
    private var denied: Set<String> = []

    private func settings(grants: PluginCapabilityGrantStore = .init()) throws -> SettingsWindowModel {
        grants.agree(to: manifest)
        let registry = PluginRegistry(grantStore: grants, systemPermissionCheck: { [unowned self] _ in accessibility }, externalAppExists: { _ in true })
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/access"), manifest: manifest))
        let empty = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty, .empty]))
        // macOS was asked before, so Allow opens System Settings.
        let suite = "MenuItemAccessReminderTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        PrivacyPermissionsModel.systemPermissionRequestKeys.forEach { defaults.set(true, forKey: $0) }
        let model = SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: empty), metadata: .current,
            capabilityGrantStore: grants, defaults: defaults, accessibilityPermissionCheck: { [unowned self] in accessibility },
            mouseInputConflictCheck: { _ in [] })
        let denied = denied
        model.automationDenied = { denied.contains($0) }
        return model
    }

    private lazy var manifest = try! PluginManifestLoader.decode(Data("""
    {"engines":{"spinnet":"^1.0.0"},"protocol_version":"1.0","id":"test.access","name":"Notes","version":"1.0.0",
     "app_scripts":[{"id":"notes","file":"notes.applescript","bundle_id":"com.example.notes"}],
     "capabilities":["control_external_app","write_clipboard","read_selected_text"],
     "capability_scopes":[
      {"capability":"control_external_app","command_ids":["copy"],"data_types":[],"includes_existing_host_data":false,"https_hosts":[],"external_apps":[{"bundle_id":"com.example.notes","name":"Notes App","scripting":true}]},
      {"capability":"write_clipboard","command_ids":["copy"],"data_types":["text"],"includes_existing_host_data":false,"https_hosts":[],"external_apps":[]},
      {"capability":"read_selected_text","command_ids":["copy"],"data_types":["text"],"includes_existing_host_data":false,"https_hosts":[],"external_apps":[]}],
     "preset":{"readiness":"ready_to_use","is_configurable":false,"default_primary_command_id":"copy"},
     "commands":[{"id":"copy","title":"Copy","execution":"javascript","script":"main.js","is_configurable":false}]}
    """.utf8))

    /// Places the Menu Item and waits until what it misses is known.
    private func add(to model: SettingsWindowModel) {
        XCTAssertTrue(model.menuEditor.placePreset(pluginID: manifest.id.rawValue, at: 0))
        XCTAssertNotNil(model.menuEditor.editedSlots[0].item)
        let deadline = Date().addingTimeInterval(5)
        while model.accessReview != nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    func testAToastNamesTheFirstThingMissingAndAllowsIt() throws {
        let grants = PluginCapabilityGrantStore()
        denied = ["com.example.notes"]
        let model = try settings(grants: grants)
        var opened: [URL?] = []
        model.openURL = { opened.append($0); return true }
        add(to: model)
        XCTAssertEqual(model.undo.shown?.title, "Notes needs Accessibility")
        XCTAssertNil(SettingsPresentations(model: model, openURL: { _ in false }, openAccessibilitySettings: {}).nextAlert,
                     "No alert opens over Settings")
        model.undo.shownAction?.performClick(nil)
        XCTAssertEqual(opened, [PluginSystemPermission.accessibility.systemSettingsURL])
        XCTAssertNil(model.undo.shown)

        accessibility = true
        let automation = try settings(grants: grants)
        automation.openURL = { opened.append($0); return true }
        add(to: automation)
        XCTAssertEqual(automation.undo.shown?.title, "macOS does not let Spinnet control Notes App")
        automation.undo.shownAction?.performClick(nil)
        XCTAssertEqual(opened.last, MenuItemAccessReminder.automationSettingsURL)

        denied = []
        let ready = try settings(grants: grants)
        add(to: ready)
        XCTAssertNil(ready.undo.shown, "Nothing is missing")
    }

    /// The toast goes; the Slot keeps its mark, with the same way out in its
    /// menu, until the access is there.
    func testTheSlotIsMarkedUntilTheAccessIsAllowed() throws {
        let model = try settings()
        var opened: [URL] = []
        model.openURL = { opened.append($0); return true }
        add(to: model)
        XCTAssertEqual(model.menuEditor.menuSlots[0].item?.missingAccess?.reason, .systemPermissionDenied)

        let stage = RadialMenuView(slots: model.menuEditor.menuSlots, mode: .editor)
        XCTAssertNotNil(stage.accessMarkRect(at: 0))
        XCTAssertNil(stage.accessMarkRect(at: 1))
        XCTAssertNil(RadialMenuView(slots: model.menuEditor.menuSlots, mode: .editor, allowsEditing: false).accessMarkRect(at: 0),
                     "A preview has nothing to put right")
        XCTAssertNil(RadialMenuView(slots: model.menuEditor.menuSlots, mode: .runtime).accessMarkRect(at: 0))
        stage.selectEditorItem(at: 0)
        XCTAssertEqual(stage.accessibilityValue() as? String, "Notes\nEnable Accessibility in Privacy & Permissions")

        model.allowAccess(forSlotAt: 0)
        XCTAssertEqual(opened, [PluginSystemPermission.accessibility.systemSettingsURL])
        accessibility = true
        model.privacy.refreshSystemPermissionStatus()
        XCTAssertNil(model.menuEditor.menuSlots[0].item?.missingAccess)
    }
}
