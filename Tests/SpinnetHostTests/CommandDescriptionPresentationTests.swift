import SpinnetCore
import XCTest
@testable import SpinnetHost

final class CommandDescriptionPresentationTests: XCTestCase {

    func testTheRuntimeActionsMenuShowsEachDescriptionAsItsToolTip() throws {
        let primaryID = ActionID("maximise")
        let alternateID = ActionID("left-half")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: primaryID, alternateActionIDs: [alternateID]),
            primaryAction: MenuActionPresentation(
                actionID: primaryID, title: "Maximise Window", availability: .available,
                explanation: "Fills the screen, leaving the menu bar and Dock visible."
            ),
            alternateActions: [MenuActionPresentation(
                actionID: alternateID, title: "Left Half",
                availability: .unavailable(.systemPermissionDenied),
                explanation: "Fills the left half of the screen."
            )]
        )
        let menu = try XCTUnwrap(MenuPresentationController(items: [.occupied(item)]).makeActionMenu(for: 0))
        let items = menu.items.filter { !$0.isSeparatorItem }

        XCTAssertEqual(items[0].toolTip, "Fills the screen, leaving the menu bar and Dock visible.")
        // An unavailable Action still says why before what it does.
        XCTAssertEqual(
            items[1].toolTip,
            "Unavailable: \(ActionUnavailableReason.systemPermissionDenied.description)\nFills the left half of the screen."
        )
    }

    func testAnActionWithoutADescriptionKeepsItsFormerToolTip() {
        let action = MenuActionPresentation(actionID: ActionID("a"), title: "Open URL", availability: .available)
        XCTAssertEqual(action.toolTip, "Open URL")
    }

    /// The description comes from the Command registered now, so Actions
    /// configured before a Plugin described its Commands still show one.
    func testSlotsTakeDescriptionsFromTheRegisteredCommand() throws {
        let saved = CommandDeclaration(id: CommandID("run"), title: "Run", execution: .javascript,
                                       isConfigurable: false, script: "run.js")
        let described = CommandDeclaration(id: CommandID("run"), title: "Run", execution: .javascript,
                                           isConfigurable: false, script: "run.js", explanation: "Runs the example.")
        let pluginID = PluginID("com.example.described")
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/described.spinnetplugin"), manifest: PluginManifest(
            id: pluginID, name: "Described", version: "1.0.0", commands: [described],
            preset: MenuItemPresetDeclaration(readiness: .readyToUse, isConfigurable: false))))
        let action = try ActionConfiguration(id: ActionID("run"), pluginID: pluginID, command: saved, input: .null)
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(slots: [.occupied(MenuItemConfiguration(primaryActionID: action.id))])
        )
        let slots = MenuPresentationFactory.makeSlots(configuration: configuration,
                                                      plugins: InstalledPlugins(registry: registry))
        XCTAssertEqual(slots[0].item?.primaryAction.explanation, "Runs the example.")
        XCTAssertTrue(try XCTUnwrap(slots[0].item).primaryAction.isAvailable,
                      "A description is display-only, so the saved Action still matches its Command")
    }

    /// Two Actions that open different folders both read "Open Folder"; a
    /// Menu Item and an Alternate Action go by what they open.
    func testMenuItemsAndAlternateActionsGoByTheNameOfWhatTheyOpen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for name in ["Website", "照片"] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        func command(_ id: String, _ title: String, _ service: String) -> CommandDeclaration {
            CommandDeclaration(id: CommandID(id), title: title, execution: .host, isConfigurable: true, hostServiceID: service)
        }
        let path = command("path", "Open Folder", "open.path"), link = command("link", "Open URL", "open.url")
        let app = command("app", "Open Application", "open.application")
        let pluginID = PluginID("com.example.opens"), registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: folder, manifest: PluginManifest(
            id: pluginID, name: "Opens", version: "1.0.0", capabilities: [.openURL],
            commands: [path, link, app],
            preset: MenuItemPresetDeclaration(readiness: .setupRequired,
                                              defaultInputs: [link.id: .string("https://example.com/docs")]))))
        let inputs: [(CommandDeclaration, String)] = [
            (path, folder.path),
            (path, folder.appendingPathComponent("Website").path), (path, folder.appendingPathComponent("照片").path),
            (path, "/no/such/place/Moved"),
            (link, "https://www.example.com/a?b=1"), (link, "mailto:someone@example.com"),
            (link, "https://example.com/docs"), // the Plugin's own choice
            (app, "com.apple.finder"), (app, "com.example.not-installed")
        ]
        let actions = try inputs.enumerated().map {
            try ActionConfiguration(id: ActionID("\($0.offset)"), pluginID: pluginID, command: $0.element.0, input: .string($0.element.1))
        }
        // The same Actions again, each the Primary Action of its own Menu Item.
        let primaries = try inputs.enumerated().map {
            try ActionConfiguration(id: ActionID("primary-\($0.offset)"), pluginID: pluginID, command: $0.element.0,
                                    input: .string($0.element.1))
        }
        let configuration = try HostConfiguration(actions: actions + primaries, menu: MenuConfiguration(slots: [
            .occupied(MenuItemConfiguration(primaryActionID: actions[0].id, alternateActionIDs: actions.dropFirst().map(\.id)))
        ] + primaries.enumerated().map {
            .occupied(try MenuItemConfiguration(primaryActionID: $0.element.id, alias: $0.offset == 0 ? "Mine" : nil))
        }))
        let slots = MenuPresentationFactory.makeSlots(configuration: configuration, plugins: InstalledPlugins(registry: registry))
        let item = try XCTUnwrap(slots[0].item)
        let finder = ListedApp(at: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")).name
        XCTAssertEqual(item.primaryAction.title, "Open Folder")
        XCTAssertEqual(item.alternateActions.map(\.title),
                       ["Website", "照片", "Moved", "example.com", "Open URL", "Open URL", finder, "Open Application"])
        XCTAssertEqual(slots.map(\.title), [folder.lastPathComponent, "Mine", "Website", "照片", "Moved", "example.com",
                                            "Opens", "Opens", finder, "Opens"])
    }
}
