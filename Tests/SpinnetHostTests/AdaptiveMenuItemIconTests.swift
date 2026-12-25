import AppKit
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

/// Menu Items that show the icon of what they open, or of the App their
/// Plugin stands for, and the Library showing the same as the Slot.
final class AdaptiveMenuItemIconTests: XCTestCase {
    private var root: URL!
    private let pluginID = PluginID("com.example.adaptive")
    private let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")

    override func setUpWithError() throws {
        _ = NSApplication.shared
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        WebsiteIcons.current = nil
        try? FileManager.default.removeItem(at: root)
    }

    private func makeModel(_ manifest: PluginManifest, command: Int = 0, input: JSONValue = .null) throws -> MenuEditorModel {
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: root, manifest: manifest))
        let action = try ActionConfiguration(id: ActionID("run"), pluginID: pluginID, command: manifest.commands[command], input: input)
        let configuration = try HostConfiguration(actions: [action], menu: MenuConfiguration(slots: [
            .occupied(MenuItemConfiguration(primaryActionID: action.id)), .empty
        ]))
        return MenuEditorModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration))
    }

    private func opener(_ service: String, _ kind: CommandConfigurationFieldKind, icon: IconDeclaration? = nil) throws -> PluginManifest {
        try PluginManifest(id: pluginID, name: "Open", version: "1.0.0", icon: .symbol("link"), commands: [
            CommandDeclaration(id: CommandID("open"), title: "Open",
                               configurationField: CommandConfigurationField(kind: kind, title: "Target"),
                               hostServiceID: service, icon: icon)
        ])
    }

    /// A Plugin for Finder, whose two Commands have icons of their own.
    private func appPlugin(template: Bool = false, bundleIDs: [String] = ["com.apple.finder"]) throws -> PluginManifest {
        let commands = ["first", "second"].map {
            CommandDeclaration(id: CommandID($0), title: $0, execution: .javascript, isConfigurable: false,
                               script: "run.js", icon: .symbol("translate"))
        }
        return try PluginManifest(
            id: pluginID, name: "App", version: "1.0.0",
            icon: .picture(IconPicture(path: "app.png", isTemplate: template)),
            capabilities: [.controlExternalApp],
            capabilityScopes: [PluginCapabilityScope(
                capability: .controlExternalApp, commandIDs: commands.map(\.id),
                externalApps: bundleIDs.map { .init(bundleID: $0, name: $0, scripting: true) })],
            commands: commands, preset: MenuItemPresetDeclaration(readiness: .readyToUse, isConfigurable: false))
    }

    private func slotIcon(_ model: MenuEditorModel) -> MenuItemIcon? { model.menuSlots[0].item?.icon }
    private func libraryIcon(_ model: MenuEditorModel) throws -> MenuItemIcon {
        MenuItemIcon(preset: try XCTUnwrap(model.editor.installedPlugins.menuItemPreset(pluginID)))
    }

    func testAnAppPluginShowsTheInstalledAppsIconInTheLibraryAndEverySlot() throws {
        for command in 0...1 {
            let model = try makeModel(appPlugin(), command: command)
            XCTAssertEqual(slotIcon(model)?.picture?.url.lastPathComponent, "Finder.app")
            XCTAssertEqual(slotIcon(model)?.picture?.isFinderIcon, true)
            XCTAssertEqual(slotIcon(model), try libraryIcon(model))
            XCTAssertEqual(model.presetPreview(pluginID: pluginID.rawValue)?.icon, slotIcon(model))
            XCTAssertEqual(model.menuSlots[0].item?.primaryAction.icon, MenuItemIcon(symbolName: "translate"),
                           "Among the item's other Actions it keeps its Command Icon")
        }
    }

    func testAnAppThatIsNotInstalledShowsThePackagedPictureInBoth() throws {
        let model = try makeModel(appPlugin(bundleIDs: ["com.example.not-installed"]))
        XCTAssertEqual(slotIcon(model)?.picture?.url, root.appendingPathComponent("app.png"))
        XCTAssertEqual(slotIcon(model), try libraryIcon(model))
    }

    func testAPluginWithADrawnIconOrSeveralAppsKeepsItsOwnIcon() throws {
        XCTAssertNil(try appPlugin(template: true).representedApp)
        XCTAssertNil(try appPlugin(bundleIDs: ["com.apple.finder", "com.apple.Safari"]).representedApp)
    }

    func testFilesFoldersAndAppsShowTheirFinderIcons() throws {
        let file = root.appendingPathComponent("Notes.txt")
        try Data("a".utf8).write(to: file)
        for (service, kind, input, expected) in [
            ("open.path", CommandConfigurationFieldKind.file, file.path, file), ("open.path", .folder, root.path, root!),
            ("open.application", .application, finder.path, finder), ("open.application", .application, "com.apple.finder", finder)
        ] {
            let model = try makeModel(opener(service, kind), input: .string(input))
            let picture = try XCTUnwrap(slotIcon(model)?.picture, input)
            XCTAssertEqual(picture.url.standardizedFileURL.path, expected.standardizedFileURL.path)
            XCTAssertTrue(picture.isFinderIcon)
            for isDark in [false, true] {
                let image = try XCTUnwrap(PackagePictures.image(of: picture, isDark: isDark))
                XCTAssertGreaterThan(max(image.size.width, image.size.height), 150, "Trimmed to its body, not shrunk")
            }
            XCTAssertEqual(MenuItemConfigurationDraft(editor: model.editor, slotIndex: 0).defaultIcon, slotIcon(model))
        }
        let missing = try makeModel(opener("open.path", .file), input: .string(root.path + "/gone.txt"))
        XCTAssertEqual(slotIcon(missing), MenuItemIcon(symbolName: "link"))
    }

    func testAWebsiteShowsItsIconAndTitleOnceFetched() throws {
        let transport = RecordedGitHubTransport()
        let bitmap = CurrentAppIcons.bitmap(of: NSWorkspace.shared.icon(forFile: finder.path), pixelSide: 128)
        let png = try XCTUnwrap((bitmap?.representations.first as? NSBitmapImageRep)?.representation(using: .png, properties: [:]))
        transport.answer("https://example.com/", body: Data("<title>Example Site</title>".utf8))
        transport.answer("https://example.com/favicon.ico", body: png)
        let icons = WebsiteIcons(transport: transport, directory: root.appendingPathComponent("Icons"), runInBackground: { $0() })
        WebsiteIcons.current = icons
        let model = try makeModel(opener("open.url", .url), input: .string("https://example.com/page"))
        XCTAssertEqual(slotIcon(model), MenuItemIcon(symbolName: "link"))
        XCTAssertEqual(model.menuSlots[0].title, "example.com")
        XCTAssertEqual(transport.requests.count, 0, "Showing a Menu asks nothing")

        icons.prepare(for: model.editor.installedPlugins.websites(of: model.editor.configuration.actions))
        model.refreshMenuSlots()
        let picture = try XCTUnwrap(slotIcon(model)?.picture)
        XCTAssertFalse(picture.isFinderIcon)
        XCTAssertEqual(model.menuSlots[0].title, "Example Site")
        let draft = MenuItemConfigurationDraft(editor: model.editor, slotIndex: 0)
        XCTAssertEqual(draft.defaultName, "Example Site", "The Alias field shows it while empty")
        XCTAssertEqual(draft.alias, "")
        draft.setInputText("https://other.example.org/x", for: draft.primaryCommandID)
        XCTAssertEqual(draft.defaultName, "other.example.org")
        XCTAssertNotNil(PackagePictures.image(of: picture, isDark: false))
    }

    func testACommandsOwnIconComesBeforeWhatItOpens() throws {
        let model = try makeModel(opener("open.url", .url, icon: .symbol("star")), input: .string("https://example.com"))
        XCTAssertEqual(model.editor.installedPlugins.websites(of: model.editor.configuration.actions), [])
        let folder = try makeModel(opener("open.path", .folder, icon: .symbol("star")), input: .string(root.path))
        XCTAssertEqual(folder.menuSlots[0].item?.primaryAction.icon, MenuItemIcon(symbolName: "star"))
        XCTAssertEqual(slotIcon(folder), try libraryIcon(folder))
    }
}
