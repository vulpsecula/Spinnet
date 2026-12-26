import SpinnetTestSupport
import Foundation
import XCTest
@testable import SpinnetCore

final class PluginViewHostActionsTests: XCTestCase {
    private static let fixture = TestRepository.tests
        .appendingPathComponent("Fixtures/ViewGallery.spinnetplugin", isDirectory: true)

    private var package: PluginPackage!
    private var grants: PluginCapabilityGrantStore!
    private var accessibilityGranted = true
    private var copied: [String] = []
    private var opened: [URL] = []
    private var inserted: [(String, PluginViewInsertionTarget)] = []
    private var deliveries: [(PluginHostServiceError?) -> Void] = []
    private var settingsShown: [PluginID] = []
    private var stored: [String: JSONValue] = [:]
    private var actions: PluginViewHostActions!

    override func setUpWithError() throws {
        package = try PluginManifestLoader.load(packageAt: Self.fixture)
        grants = PluginCapabilityGrantStore()
        grants.agree(to: package.manifest)
        accessibilityGranted = true
        copied = []
        opened = []
        inserted = []
        deliveries = []
        settingsShown = []
        stored = [:]
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { [unowned self] _ in self.accessibilityGranted },
            clipboard: .init(
                selectedTextProvider: { "" },
                clipboardWriter: { _ in XCTFail("A standard action does not go through the service's own effect") }
            )
        )
        let package = package!
        actions = PluginViewHostActions(
            authorize: { service, action in try broker.authorize(service, for: package, action: action) },
            manifest: { $0 == package.manifest.id ? package.manifest : nil },
            copyText: { [unowned self] in copied.append($0) },
            openURL: { [unowned self] in opened.append($0) },
            insertText: { [unowned self] text, target, finished in
                inserted.append((text, target))
                deliveries.append(finished)
            },
            openPluginSettings: { [unowned self] in settingsShown.append($0) },
            readSettings: { [unowned self] manifest in manifest.resolvedSettings(stored: stored) },
            writeSettings: { [unowned self] _, values in stored = values }
        )
    }

    func testEachStandardActionIsPerformedByTheHostWhenItsCapabilityIsGranted() throws {
        let action = try self.action()
        let origin = PluginViewOrigin(processIdentifier: 42, name: "TextEdit")

        try actions.perform(.copyText("copied"), for: action, origin: origin)
        try actions.perform(.openURL(" https://example.com/page "), for: action, origin: origin)
        try actions.perform(.insertText("inserted"), for: action, origin: origin)
        try actions.perform(.openPluginSettings, for: action, origin: origin)

        XCTAssertEqual(copied, ["copied"])
        XCTAssertEqual(opened, [URL(string: "https://example.com/page")])
        XCTAssertEqual(inserted.map(\.0), ["inserted"])
        XCTAssertEqual(inserted.map(\.1), [.origin(origin)], "Text goes into the App the view came from")
        XCTAssertEqual(settingsShown, [package.manifest.id])
    }

    func testAStandardActionWhoseCapabilityIsNotGrantedIsRefusedWithItsRepairRoute() throws {
        let action = try self.action()
        let refused: [(PluginViewStandardAction, PluginCapability)] = [
            (.copyText("x"), .writeClipboard), (.openURL("https://example.com"), .openURL),
            (.insertText("x"), .insertIntoFocusedApp)
        ]
        for (standard, capability) in refused {
            grants.removeConsent(for: package.manifest.id)
            XCTAssertThrowsError(try actions.perform(standard, for: action, origin: nil)) { error in
                XCTAssertEqual(error as? PluginHostServiceError, .capabilityDenied(capability))
                let failure = actions.failure(error, for: action)
                XCTAssertEqual(failure.category, .capabilityDenied)
                XCTAssertEqual(PluginViewRepairRoute(failure), .pluginSettings)
            }
        }
        XCTAssertEqual(copied, [])
        XCTAssertEqual(opened, [])
        XCTAssertTrue(inserted.isEmpty)

        try actions.perform(.openPluginSettings, for: action, origin: nil)
        XCTAssertEqual(settingsShown, [package.manifest.id], "Opening Plugin Settings needs no Capability")
    }

    func testAStandardActionReportsWhenItsEffectFinishes() throws {
        let action = try self.action()
        var outcomes: [String: PluginHostServiceError?] = [:]
        try actions.perform(.copyText("copied"), for: action, origin: nil) { outcomes["copy"] = $0 }
        XCTAssertEqual(outcomes["copy"], .some(nil))

        try actions.perform(.insertText("inserted"), for: action, origin: nil) { outcomes["insert"] = $0 }
        XCTAssertFalse(outcomes.keys.contains("insert"), "Still being typed")
        deliveries.first?(.unavailable("The App to insert into is no longer open"))
        XCTAssertEqual(outcomes["insert"], .some(.unavailable("The App to insert into is no longer open")))
    }

    func testInsertingTextNeedsAccessibilityAsInsertTextDoes() throws {
        accessibilityGranted = false
        XCTAssertThrowsError(try actions.perform(.insertText("x"), for: try action(), origin: nil)) { error in
            XCTAssertEqual(error as? PluginHostServiceError, .systemPermissionDenied(.accessibility))
            XCTAssertEqual(PluginViewRepairRoute(actions.failure(error, for: try! action())), .privacyAndPermissions)
        }
        XCTAssertTrue(inserted.isEmpty)
    }

    func testOpeningALinkFollowsTheOpenURLRules() throws {
        for link in ["javascript:alert(1)", "file:///etc/hosts", "", "not a link"] {
            XCTAssertThrowsError(try actions.perform(.openURL(link), for: try action(), origin: nil), link) {
                guard case .invalidInput = $0 as? PluginHostServiceError else { return XCTFail("\($0)") }
            }
        }
        XCTAssertEqual(opened, [])
    }

    func testAnotherPluginsActionCannotPerformIt() throws {
        let other = try ActionConfiguration(
            id: ActionID("other"), pluginID: PluginID("com.example.other"),
            command: CommandDeclaration(id: CommandID("gallery.form"), title: "Form", execution: .javascript,
                                        script: "gallery.js"),
            input: .null)
        XCTAssertThrowsError(try actions.perform(.copyText("x"), for: other, origin: nil))
        XCTAssertEqual(copied, [])
    }

    func testASettingControlShowsWhatIsStoredNow() throws {
        let tone = try XCTUnwrap(control("tone"))
        XCTAssertEqual(actions.value(of: tone, pluginID: package.manifest.id), .string("plain"))
        stored = ["tone": .string("warm")]
        XCTAssertEqual(actions.value(of: tone, pluginID: package.manifest.id), .string("warm"))
    }

    func testASettingChangeIsStoredAsPluginSettingsAreAndThenBecomesAnEvent() throws {
        let event = try actions.changeSetting("tone", to: .string("warm"), pluginID: package.manifest.id)

        XCTAssertEqual(event, .settingChanged(key: "tone", value: .string("warm")))
        XCTAssertEqual(stored, ["tone": .string("warm"), "shout": .bool(false), "from": .string("en"), "into": .string("de")])
        XCTAssertEqual(try actions.changeSetting("shout", to: .bool(true), pluginID: package.manifest.id),
                       .settingChanged(key: "shout", value: .bool(true)))
        XCTAssertEqual(stored, ["tone": .string("warm"), "shout": .bool(true), "from": .string("en"), "into": .string("de")])
    }

    func testASettingValueItsFieldCannotHoldIsRefusedAndNothingIsStored() throws {
        for (key, value) in [("tone", JSONValue.string("loud")), ("shout", .string("yes")), ("missing", .bool(true))] {
            XCTAssertThrowsError(try actions.changeSetting(key, to: value, pluginID: package.manifest.id), key)
        }
        XCTAssertEqual(stored, [:])
    }

    func testASwapStoresBothSettingsExchangedAndBecomesOneEvent() throws {
        stored = ["from": .string("en"), "into": .string("fr")]
        let event = try actions.swapSettings("from", "into", pluginID: package.manifest.id)

        XCTAssertEqual(event, .settingsSwapped(first: "from", second: "into"))
        XCTAssertEqual(stored["from"], .string("fr"))
        XCTAssertEqual(stored["into"], .string("en"))
        XCTAssertEqual(stored["tone"], .string("plain"), "The other settings are kept")
    }

    func testASwapEitherSettingCannotTakeIsRefusedAndNothingIsStored() throws {
        stored = ["from": .string("en"), "into": .string("fr")]
        for (first, second) in [("from", "tone"), ("tone", "shout"), ("from", "from"), ("from", "missing")] {
            XCTAssertThrowsError(try actions.swapSettings(first, second, pluginID: package.manifest.id), "\(first) \(second)")
        }
        XCTAssertEqual(stored, ["from": .string("en"), "into": .string("fr")])
    }

    func testEachRefusalNamesTheRouteThatRepairsIt() {
        func failure(_ category: ActionFailureCategory, _ message: String = "") -> ActionFailure {
            ActionFailure(pluginID: PluginID("p"), actionID: ActionID("a"), category: category, message: message)
        }
        XCTAssertEqual(PluginViewRepairRoute(failure(.capabilityDenied)), .pluginSettings)
        XCTAssertEqual(PluginViewRepairRoute(failure(.systemPermissionDenied)), .privacyAndPermissions)
        XCTAssertNil(PluginViewRepairRoute(failure(.timedOut)))
        XCTAssertNil(PluginViewRepairRoute(failure(.hostServiceFailed)))
        XCTAssertEqual(PluginViewRepairRoute.pluginSettings.guidance, "See this Plugin's settings and what it can access")
        XCTAssertEqual(ActionUnavailableReason.capabilityDenied.description, "Allow this Plugin's access in the Library")
        XCTAssertEqual(PluginViewRepairRoute.privacyAndPermissions.guidance,
                       ActionUnavailableReason.systemPermissionDenied.description)
    }

    private func action() throws -> ActionConfiguration {
        let command = try XCTUnwrap(package.manifest.commands.first { $0.id == CommandID("gallery.form") })
        return try ActionConfiguration(id: ActionID("gallery"), pluginID: package.manifest.id, command: command,
                                       input: .null)
    }

    private func control(_ key: String) throws -> PluginViewSettingControl? {
        try PluginViewDescription(parsing: .object([
            "title": .string("T"), "settings": .array([.object(["key": .string(key)])]),
            "actions": .array([.object(["id": .string("a"), "title": .string("A")])])
        ]), settingsFields: package.manifest.settingsFields).settings.first
    }
}
