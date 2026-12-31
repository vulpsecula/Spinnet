#if DEBUG
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

/// One Spinnet's saved data, in a temporary folder and suite.
private struct SavedSpinnet {
    let folder: URL
    let suite = TestDefaults.suite("ConfigurationFile")
    var defaults: UserDefaults { TestDefaults.open(suite) }
    var files: SavedDataFiles { SavedDataFiles(directory: folder) }
    var replacement: ConfigurationReplacement { ConfigurationReplacement(dataDirectory: folder, defaults: defaults) }

    /// Every saved file but the import's own folder, with what it holds.
    /// Clipboard History is compared by meaning, as it is encoded anew.
    func contents() throws -> [String: Data] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [:] }
        return try ConfigurationFile.files(in: folder).filter {
            !$0.hasPrefix("Configuration Import/") && !$0.hasPrefix("ClipboardHistory/")
        }.reduce(into: [:]) { $0[$1] = try Data(contentsOf: folder.appendingPathComponent($1)) }
    }

    func preferences() -> NSDictionary {
        (defaults.persistentDomain(forName: suite) ?? [:]) as NSDictionary
    }

    func clipboard() throws -> [String] {
        let store = try ClipboardHistoryStore(fileURL: files.clipboardHistoryFile)
        return try store.query().entries.map(\.text) + ["\(store.settings)", "\(store.excludedApplications)"]
    }
}

final class ConfigurationFileTests: XCTestCase {
    private let safari = AppBundleIdentifier(validating: "com.apple.Safari")!
    private let translator = PluginID("com.spinnet.translator")
    private let keepAwake = PluginID("com.spinnet.coffee")
    private let screenshot = PluginID("com.spinnet.builtin.screenshot")
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ConfigurationFile-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func spinnet(_ name: String) -> SavedSpinnet { SavedSpinnet(folder: root.appendingPathComponent(name, isDirectory: true)) }

    private func install(_ names: [String], in spinnet: SavedSpinnet) throws {
        let packages = root.appendingPathComponent("Packages-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: packages, withIntermediateDirectories: true)
        for name in names {
            let source = try OfficialPluginFixtures.named(name).rootURL
            try FileManager.default.copyItem(at: source, to: packages.appendingPathComponent(source.lastPathComponent))
        }
        let report = try DevelopmentPluginInstall(dataDirectory: spinnet.folder, defaults: spinnet.defaults).installPackages(in: packages)
        XCTAssertFalse(report.failed, report.lines.joined(separator: "\n"))
    }

    private func collect(_ text: String, retentionDays: Int, in spinnet: SavedSpinnet, copiedAt: Date = Date()) throws {
        let store = try ClipboardHistoryStore(fileURL: spinnet.files.clipboardHistoryFile, now: { copiedAt })
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: retentionDays))
        try store.applyControl(.excludeApplications(["com.example.\(text)"]))
        try store.observe(changeCount: 1, content: .init(text: text, type: .text), sourceName: "Notes", sourceBundleID: "com.apple.Notes")
    }

    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!

    /// Everything a user can configure, and what must stay behind.
    private func configured() throws -> SavedSpinnet {
        let spinnet = spinnet("Source")
        try install(["Keep Awake", "Screenshot", "Translator"], in: spinnet)
        let picture = try MenuItemIconPictures(directory: spinnet.files.url(SavedDataFiles.icons)).add(png, titled: "My Dot")
        _ = try MenuItemIconPictures(directory: spinnet.files.url(SavedDataFiles.icons))
            .add(try XCTUnwrap(NSImage(systemSymbolName: "star", accessibilityDescription: nil)?.tiffRepresentation), titled: "Unused")
        let actions = try ["one", "two"].map {
            try ActionConfiguration(id: ActionID($0), pluginID: PluginID("com.example.gone"),
                                    command: CommandDeclaration(id: CommandID("open"), title: "Open", hostServiceID: "open.url"),
                                    input: .string("https://example.com/\($0)"))
        }
        var slots = Array(repeating: MenuSlotConfiguration.empty, count: 6)
        slots[0] = .occupied(try MenuItemConfiguration(primaryActionID: ActionID("one"), alias: "Mine", icon: .picture(picture)))
            .withOverride(AppSlotOverride(item: try MenuItemConfiguration(primaryActionID: ActionID("two"))), for: safari)
        try HostConfigurationStore(fileURL: spinnet.files.url(SavedDataFiles.configuration))
            .save(HostConfiguration(actions: actions, menu: MenuConfiguration(slots: slots)))
        try PluginSettingsStore(fileURL: spinnet.files.url(SavedDataFiles.pluginSettings)).setValues(["note": .string("kept")], for: keepAwake)
        try PluginStorage(directory: spinnet.files.url(SavedDataFiles.pluginStorage)).setValue(.string("remembered"), forKey: "a/b", of: keepAwake)
        try collect("secretcopy", retentionDays: 7, in: spinnet)
        try Data("[]".utf8).write(to: spinnet.files.url(SavedDataFiles.capabilityDecisions))
        try Data("journal".utf8).write(to: spinnet.files.url("ReviewedTasks"))
        let defaults = spinnet.defaults
        defaults.set("dark", forKey: MenuAppearanceConfiguration.themeDefaultsKey)
        defaults.set(false, forKey: MenuTriggerModel.enabledKey)
        defaults.set(0.35, forKey: MenuTriggerConfiguration.Keys.mouseOpeningDelay)
        defaults.set(["example/plugins"], forKey: PluginRepositoryModel.repositoriesKey)
        defaults.set("zh-Hans", forKey: InterfaceLanguageModel.choiceKey)
        ScreenshotSettings(afterCapture: .copyAndSave, saveFolder: FileManager.default.homeDirectoryForCurrentUser.path + "/Pictures")
            .save(to: defaults)
        for key in SavedPreferences.staysOnThisMac { defaults.set("stays-\(key)", forKey: key) }
        defaults.set(true, forKey: ClipboardHistorySettingsModel.Keys.collectionAsked)
        return spinnet
    }

    /// A Spinnet in use, different in everything.
    private func inUse(copiedAt: Date = Date()) throws -> SavedSpinnet {
        let spinnet = spinnet("Present-\(UUID())")
        try install(["Screenshot"], in: spinnet)
        try HostConfigurationStore(fileURL: spinnet.files.url(SavedDataFiles.configuration))
            .save(HostConfiguration(actions: [], menu: MenuConfiguration(slots: Array(repeating: .empty, count: 4))))
        try PluginStorage(directory: spinnet.files.url(SavedDataFiles.pluginStorage)).setValue(.string("mine"), forKey: "k", of: screenshot)
        try Data("[]".utf8).write(to: spinnet.files.url(SavedDataFiles.capabilityDecisions))
        try Data("mine".utf8).write(to: spinnet.files.url("ReviewedTasks"))
        try collect("mycopy", retentionDays: 30, in: spinnet, copiedAt: copiedAt)
        spinnet.defaults.set("light", forKey: MenuAppearanceConfiguration.themeDefaultsKey)
        spinnet.defaults.set("120", forKey: MenuAppearanceConfiguration.menuSizeDefaultsKey)
        spinnet.defaults.set("trial", forKey: KeychainActivationStore.trialStartDefaultsKey)
        return spinnet
    }

    private func export(_ spinnet: SavedSpinnet) throws -> URL {
        let file = root.appendingPathComponent("\(UUID()).spinnetconfig")
        try ConfigurationExporter(dataDirectory: spinnet.folder, defaults: spinnet.defaults).export(to: file)
        return file
    }

    private func unpacked(_ file: URL) throws -> URL {
        let folder = root.appendingPathComponent("Unpacked-\(UUID())", isDirectory: true)
        try ZipArchive.unpack(Data(contentsOf: file), into: folder, limits: ConfigurationFile.limits)
        return folder
    }

    private func stage(_ file: URL, in spinnet: SavedSpinnet) throws -> StagedConfiguration {
        try ConfigurationImporter(dataDirectory: spinnet.folder, defaults: spinnet.defaults).stage(file)
    }

    private func importing(_ file: URL, into spinnet: SavedSpinnet) throws {
        try spinnet.replacement.schedule(stage(file, in: spinnet))
        XCTAssertEqual(spinnet.replacement.applyAtLaunch(), .imported)
        spinnet.replacement.launchSucceeded()
    }

    private func assertHoldsTheSourcesConfiguration(_ spinnet: SavedSpinnet, line: UInt = #line) throws {
        let source = self.spinnet("Source")
        let store = HostConfigurationStore(fileURL: spinnet.files.url(SavedDataFiles.configuration))
        let configuration = try XCTUnwrap(try store.load())
        XCTAssertEqual(configuration, try HostConfigurationStore(fileURL: source.files.url(SavedDataFiles.configuration)).load(), line: line)
        let pictures = MenuItemIconPictures(directory: spinnet.files.url(SavedDataFiles.icons))
        XCTAssertEqual(pictures.names.map { pictures.title(of: $0) }, ["My Dot"], "Only the picture in use, with its name", line: line)
        let plugins = try spinnet.files.loadPlugins()
        XCTAssertEqual(Set(plugins.registry.manifests().map(\.id)), [keepAwake, screenshot, translator], line: line)
        for manifest in plugins.registry.manifests() { XCTAssertEqual(plugins.grants.missing(in: manifest), [], line: line) }
        XCTAssertEqual(try PluginSettingsStore(fileURL: spinnet.files.url(SavedDataFiles.pluginSettings)).values(for: keepAwake)["note"],
                       .string("kept"), line: line)
        let storage = PluginStorage(directory: spinnet.files.url(SavedDataFiles.pluginStorage))
        XCTAssertEqual(try storage.value(forKey: "a/b", of: keepAwake), .string("remembered"), line: line)
        XCTAssertEqual(try storage.keys(of: screenshot), [], line: line)
        let defaults = spinnet.defaults
        XCTAssertEqual(defaults.string(forKey: MenuAppearanceConfiguration.themeDefaultsKey), "dark", line: line)
        XCTAssertNil(defaults.object(forKey: MenuAppearanceConfiguration.menuSizeDefaultsKey), "What the file does not set is unset", line: line)
        XCTAssertEqual(defaults.object(forKey: MenuTriggerModel.enabledKey) as? Bool, false, line: line)
        XCTAssertEqual(defaults.double(forKey: MenuTriggerConfiguration.Keys.mouseOpeningDelay), 0.35, line: line)
        XCTAssertEqual(defaults.stringArray(forKey: InterfaceLanguageModel.appleLanguagesKey), ["zh-Hans"], line: line)
        XCTAssertEqual(ScreenshotSettings(defaults: defaults).saveFolder, "~/Pictures", line: line)
        let clipboard = try XCTUnwrap(try ClipboardHistoryStore.savedSettings(at: spinnet.files.clipboardHistoryFile), line: line)
        XCTAssertTrue(clipboard.enabled, line: line)
        XCTAssertEqual(clipboard.retentionDays, 7, line: line)
        XCTAssertTrue(clipboard.excludedApplications.contains("com.example.secretcopy"), line: line)
    }

    // MARK: Export

    func testTheFileLeavesOutWhatIsPrivateOrBelongsToThisMac() throws {
        let source = try configured()
        let before = try source.contents()
        let folder = try unpacked(export(source))
        let paths = try ConfigurationFile.files(in: folder)
        let known = ["manifest.json", "configuration.json", "PluginSettings.json", "plugin-access.json", "preferences.json",
                     "clipboard-history.json", "icon-names.json"]
        XCTAssertEqual(paths.filter { !$0.contains("/") }.sorted(), known.sorted())
        XCTAssertEqual(Set(paths.compactMap { $0.contains("/") ? $0.components(separatedBy: "/")[0] : nil }),
                       ["Plugins", "PluginStorage", "Menu Item Icons"])
        let everything = try paths.map { String(decoding: try Data(contentsOf: folder.appendingPathComponent($0)), as: UTF8.self) }
        XCTAssertFalse(everything.contains { $0.contains("stays-") }, "A preference of this Mac is in the file")
        XCTAssertFalse(everything.contains { $0.contains("journal") })
        XCTAssertFalse(everything.contains { $0.contains("secretcopy") && !$0.contains("com.example.secretcopy") })
        XCTAssertFalse(everything.contains { $0.contains(FileManager.default.homeDirectoryForCurrentUser.path) },
                       "The home folder's name is the user's")
        XCTAssertEqual(try source.contents(), before, "Exporting changes nothing")
    }

    func testExportingAnEmptySpinnetAndOverAnEarlierFile() throws {
        let empty = spinnet("Empty")
        let file = try export(empty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: empty.folder.path))
        try ConfigurationExporter(dataDirectory: configured().folder, defaults: empty.defaults).export(to: file)
        XCTAssertEqual(try stage(file, in: empty).plugins.count, 3)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".") }, [])
    }

    func testAPluginWhosePackageIsLostDoesNotStopTheExport() throws {
        let source = try configured()
        let name = try XCTUnwrap(source.files.installedIndex()[screenshot.rawValue])
        try FileManager.default.removeItem(at: source.files.pluginsDirectory.appendingPathComponent(name))
        XCTAssertEqual(Set(try stage(export(source), in: spinnet("Other")).plugins.map(\.id)), [keepAwake, translator])
    }

    // MARK: Import

    func testAnotherSpinnetTakesTheConfigurationAndKeepsWhatIsItsOwn() throws {
        let file = try export(configured())
        for present in [spinnet("New"), try inUse()] {
            let trial = present.defaults.string(forKey: KeychainActivationStore.trialStartDefaultsKey)
            let copies = try? ClipboardHistoryStore(fileURL: present.files.clipboardHistoryFile).query().entries.map(\.text)
            let journal = try? Data(contentsOf: present.files.url("ReviewedTasks"))
            try importing(file, into: present)
            try assertHoldsTheSourcesConfiguration(present)
            XCTAssertEqual(present.defaults.string(forKey: KeychainActivationStore.trialStartDefaultsKey), trial)
            XCTAssertEqual(try ClipboardHistoryStore(fileURL: present.files.clipboardHistoryFile).query().entries.map(\.text), copies)
            XCTAssertEqual(try? Data(contentsOf: present.files.url("ReviewedTasks")), journal)
            XCTAssertNotNil(present.replacement.undoableImportDate)
            present.replacement.discardUndo()
            XCTAssertFalse(present.files.exists("Configuration Import"))
        }
    }

    func testAnUnpackedFolderImportsToo() throws {
        let folder = try unpacked(export(configured()))
        try FileManager.default.removeItem(at: folder.appendingPathComponent("PluginStorage"))
        XCTAssertEqual(try stage(folder, in: spinnet("New")).plugins.count, 3)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("configuration.json").path))
    }

    func testAnIndependentSlotArrangementSurvivesExportAndImport() throws {
        let source = try configured()
        let store = HostConfigurationStore(fileURL: source.files.url(SavedDataFiles.configuration))
        let editor = HostConfigurationEditor(registry: PluginRegistry(), configuration: try XCTUnwrap(store.load()))
        try editor.duplicateSlot(at: 0, for: safari)
        try editor.removeSlot(at: 3, for: safari)
        try editor.removeSlot(at: 3, for: safari)
        try store.save(editor.configuration)
        let target = spinnet("Destination"), file = try export(source)
        let staged = try stage(file, in: target)
        XCTAssertEqual(staged.slotCount, 6)
        XCTAssertEqual(staged.overrideCount, 4)
        try target.replacement.schedule(staged)
        XCTAssertEqual(target.replacement.applyAtLaunch(), .imported)
        target.replacement.launchSucceeded()
        try assertHoldsTheSourcesConfiguration(target)
    }

    func testTheImportSaysWhatItAgreesToAndWhatIsMissing() throws {
        let file = try export(configured())
        let present = try inUse()
        let staged = try stage(file, in: present)
        XCTAssertEqual(Set(staged.access.map(\.manifest.id)), [keepAwake, translator], "This Mac already allowed Screenshot")
        XCTAssertTrue(staged.startsClipboardCollection)
        present.defaults.set(true, forKey: ClipboardHistorySettingsModel.Keys.collectionAsked)
        XCTAssertFalse(try stage(file, in: present).startsClipboardCollection)
        XCTAssertEqual(staged.spinnetVersion, SpinnetReleaseLabel.current())
    }

    func testAFileNeverGrantsMoreThanItsPluginAsksForNorHalfOfIt() throws {
        let folder = try unpacked(export(configured()))
        let file = folder.appendingPathComponent("plugin-access.json")
        var consents = try JSONDecoder().decode([PluginConsent].self, from: Data(contentsOf: file))
        consents = consents.map {
            switch $0.pluginID {
            case screenshot: return PluginConsent(pluginID: $0.pluginID, grants: $0.grants + [PluginCapabilityGrant(.readClipboardHistory)])
            case keepAwake: return PluginConsent(pluginID: $0.pluginID, grants: Array($0.grants.prefix(1)))
            default: return $0
            }
        } + [PluginConsent(pluginID: PluginID("com.example.absent"), grants: [PluginCapabilityGrant(.keepAwake)])]
        try JSONEncoder().encode(consents).write(to: file)
        let present = spinnet("New")
        let staged = try stage(folder, in: present)
        XCTAssertFalse(staged.access.contains { $0.manifest.id == keepAwake }, "Nothing is agreed to, so nothing is listed")
        try present.replacement.schedule(staged)
        XCTAssertEqual(present.replacement.applyAtLaunch(), .imported)
        let saved = try JSONDecoder().decode([PluginConsent].self, from: Data(contentsOf: present.files.url(SavedDataFiles.consents)))
        XCTAssertEqual(Set(saved.map(\.pluginID)), [screenshot, translator])
        let manifest = try OfficialPluginFixtures.named("Screenshot").manifest
        XCTAssertEqual(saved.first { $0.pluginID == screenshot }, PluginConsent(to: manifest))
    }

    func testADamagedOrNewerFileChangesNothing() throws {
        let file = try export(configured())
        let present = try inUse()
        let before = (try present.contents(), present.preferences(), try present.clipboard())
        func refuse(_ change: (URL) throws -> Void, newer: Bool = false, line: UInt = #line) throws {
            let folder = try unpacked(file)
            try change(folder)
            let changed = root.appendingPathComponent("\(UUID()).spinnetconfig")
            let paths = try ConfigurationFile.files(in: folder)
            try ZipArchive.write(paths.map { .init(path: $0, content: .file(folder.appendingPathComponent($0))) },
                                 to: changed, limits: ConfigurationFile.limits)
            try assertRefused(changed, newer: newer, line: line)
        }
        func assertRefused(_ file: URL, newer: Bool = false, line: UInt = #line) throws {
            XCTAssertThrowsError(try stage(file, in: present), line: line) { error in
                switch error as? ConfigurationFileError {
                case .damaged: XCTAssertFalse(newer, line: line)
                case .needsNewerSpinnet: XCTAssertTrue(newer, line: line)
                case nil: XCTFail("\(error)", line: line)
                }
            }
            XCTAssertEqual(present.replacement.applyAtLaunch(), .nothing, line: line)
            XCTAssertEqual(try present.contents(), before.0, line: line)
            XCTAssertEqual(present.preferences(), before.1, line: line)
            XCTAssertEqual(try present.clipboard(), before.2, line: line)
        }
        func edit(_ name: String, _ change: @escaping (String) -> String) -> (URL) throws -> Void {
            { folder in
                let url = folder.appendingPathComponent(name)
                try Data(change(String(contentsOf: url, encoding: .utf8)).utf8).write(to: url)
            }
        }
        try refuse(edit("configuration.json") { $0 + " " })
        try refuse { try Data("x".utf8).write(to: $0.appendingPathComponent("extra")) }
        try refuse { try FileManager.default.removeItem(at: $0.appendingPathComponent("preferences.json")) }
        try refuse { try FileManager.default.removeItem(at: $0.appendingPathComponent("manifest.json")) }
        try refuse(edit("manifest.json") { $0.replacingOccurrences(of: "\"format_version\" : 1", with: "\"format_version\" : 2") }, newer: true)
        let cut = root.appendingPathComponent("cut.spinnetconfig")
        try Data(contentsOf: file).dropLast(2000).write(to: cut)
        try assertRefused(cut)
        try Data("not a configuration".utf8).write(to: cut)
        try assertRefused(cut)

        // An unpacked folder's checksums are not checked, its contents are.
        for (name, contents) in [("configuration.json", "{"), ("preferences.json", "{\"appearance.theme\": 3}"),
                                 ("clipboard-history.json", "{\"collecting\":true,\"retention_days\":900,\"excluded_applications\":[]}"),
                                 ("Plugins/installed.json", "{\"com.example\":\"../../elsewhere.spinnetplugin\"}"),
                                 ("Plugins/installed.json", "{\"com.example\":\"absent.spinnetplugin\"}")] {
            let folder = try unpacked(file)
            try edit(name) { _ in contents }(folder)
            try assertRefused(folder)
        }
        let linked = try unpacked(file)
        try FileManager.default.createSymbolicLink(at: linked.appendingPathComponent("link"), withDestinationURL: root)
        try assertRefused(linked)
    }

    func testAPluginThisSpinnetCannotLoadIsRefusedAndTheRestImports() throws {
        let folder = try unpacked(export(configured()))
        let index = try SavedDataFiles(directory: folder).installedIndex()
        let manifest = folder.appendingPathComponent("Plugins").appendingPathComponent(try XCTUnwrap(index[keepAwake.rawValue]))
            .appendingPathComponent("manifest.json")
        var fields = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as! [String: Any]
        fields["engines"] = ["spinnet": ">=99.0.0"]
        try JSONSerialization.data(withJSONObject: fields).write(to: manifest)
        let staged = try stage(folder, in: spinnet("New"))
        XCTAssertEqual(staged.refusedPlugins.map(\.id), [keepAwake])
        XCTAssertEqual(Set(staged.plugins.map(\.id)), [screenshot, translator])
    }

    // MARK: Failure and Undo

    /// Copies the saved data after every step and launches each copy, as if
    /// Spinnet had died right there.
    private func stopAfterEveryStep(of run: (ConfigurationReplacement) -> Void, in spinnet: SavedSpinnet,
                                    check: (SavedSpinnet, Int) throws -> Void) throws {
        var copies: [SavedSpinnet] = []
        var replacement = spinnet.replacement
        replacement.didStep = { [root] in
            let copy = SavedSpinnet(folder: root!.appendingPathComponent("Stopped-\(UUID())", isDirectory: true))
            try! FileManager.default.copyItem(at: spinnet.folder, to: copy.folder)
            copy.defaults.setPersistentDomain(spinnet.preferences() as! [String: Any], forName: copy.suite)
            copies.append(copy)
        }
        run(replacement)
        XCTAssertGreaterThan(copies.count, 5)
        for (step, copy) in copies.enumerated() { try check(copy, step) }
    }

    func testStoppingAnywhereInTheSwapPutsTheEarlierConfigurationBack() throws {
        let file = try export(configured())
        let present = try inUse()
        let before = (try present.contents(), present.preferences(), try present.clipboard())
        try present.replacement.schedule(stage(file, in: present))
        try stopAfterEveryStep(of: { XCTAssertEqual($0.applyAtLaunch(), .imported) }, in: present) { stopped, step in
            XCTAssertEqual(stopped.replacement.applyAtLaunch(), .putBack, "step \(step)")
            XCTAssertEqual(try stopped.contents(), before.0, "step \(step)")
            XCTAssertEqual(stopped.preferences(), before.1, "step \(step)")
            XCTAssertEqual(try stopped.clipboard(), before.2, "step \(step)")
            XCTAssertEqual(stopped.replacement.applyAtLaunch(), .nothing, "step \(step)")
        }
    }

    func testStoppingAnywhereWhilePuttingBackStillPutsItBack() throws {
        let present = try inUse()
        let before = (try present.contents(), present.preferences(), try present.clipboard())
        try importing(export(configured()), into: present)
        try present.replacement.scheduleUndo()
        try stopAfterEveryStep(of: { XCTAssertEqual($0.applyAtLaunch(), .undone) }, in: present) { stopped, step in
            // Once everything is back, only cleaning up is left to repeat.
            XCTAssertTrue([.undone, .nothing].contains(stopped.replacement.applyAtLaunch()), "step \(step)")
            XCTAssertEqual(try stopped.contents(), before.0, "step \(step)")
            XCTAssertEqual(stopped.preferences(), before.1, "step \(step)")
            XCTAssertEqual(try stopped.clipboard(), before.2, "step \(step)")
        }
    }

    /// As on a full disk: nothing more can be saved in the import's folder.
    private func withoutSaving(in spinnet: SavedSpinnet, _ body: () throws -> Void) throws {
        let folder = ConfigurationReplacement.folder(in: spinnet.files.directory)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer {
            for name in ["Configuration Import", "Discarded Configuration Import"] {
                try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: spinnet.files.url(name).path)
            }
        }
        try body()
    }

    func testAnImportWhoseSuccessCannotBeSavedStaysImported() throws {
        let present = try inUse()
        try present.replacement.schedule(stage(export(configured()), in: present))
        XCTAssertEqual(present.replacement.applyAtLaunch(), .imported)
        try withoutSaving(in: present) { present.replacement.launchSucceeded() }
        XCTAssertNil(present.replacement.undoableImportDate)
        XCTAssertEqual(present.replacement.applyAtLaunch(), .nothing)
        try assertHoldsTheSourcesConfiguration(present)
        XCTAssertFalse(present.files.exists("Discarded Configuration Import"))
    }

    func testAnImportThatCannotBeScheduledLeavesTheEarlierOneUndoable() throws {
        let file = try export(configured())
        let present = try inUse()
        let before = (try present.contents(), present.preferences(), try present.clipboard())
        try importing(file, into: present)
        let staged = try stage(file, in: present)
        try withoutSaving(in: present) { XCTAssertThrowsError(try present.replacement.schedule(staged)) }
        try present.replacement.scheduleUndo()
        XCTAssertEqual(present.replacement.applyAtLaunch(), .undone)
        XCTAssertEqual(try present.contents(), before.0)
        XCTAssertEqual(present.preferences(), before.1)
        XCTAssertEqual(try present.clipboard(), before.2)
    }

    func testAScheduledImportWhoseFilesAreGoneChangesNothing() throws {
        let present = try inUse()
        let before = try present.contents()
        let staged = try stage(export(configured()), in: present)
        try present.replacement.schedule(staged)
        staged.discard()
        XCTAssertEqual(present.replacement.applyAtLaunch(), .putBack)
        XCTAssertEqual(try present.contents(), before)
    }

    func testPuttingBackAgainKeepsWhatChangedSinceTheFirstTime() throws {
        let present = spinnet("New")
        try FileManager.default.createDirectory(at: present.files.directory, withIntermediateDirectories: true)
        try present.replacement.schedule(stage(export(configured()), in: present))
        XCTAssertEqual(present.replacement.applyAtLaunch(), .imported)
        let history = try Data(contentsOf: present.files.clipboardHistoryFile)
        try Data("unreadable".utf8).write(to: present.files.clipboardHistoryFile)
        XCTAssertEqual(present.replacement.applyAtLaunch(), .putBack)
        XCTAssertFalse(present.files.exists(SavedDataFiles.configuration))

        try Data("{}".utf8).write(to: present.files.url(SavedDataFiles.configuration))
        try history.write(to: present.files.clipboardHistoryFile)
        XCTAssertEqual(present.replacement.applyAtLaunch(), .nothing)
        XCTAssertTrue(present.files.exists(SavedDataFiles.configuration), "The user made it after the first time")
        XCTAssertFalse(try XCTUnwrap(ClipboardHistoryStore.savedSettings(at: present.files.clipboardHistoryFile)).enabled)
        XCTAssertFalse(present.files.exists("Configuration Import"))
    }

    func testALaunchThatFailsGoesBackAndSaysSoOnce() throws {
        let present = try inUse()
        let before = (try present.contents(), present.preferences())
        try present.replacement.schedule(stage(export(configured()), in: present))
        XCTAssertFalse(present.replacement.launchFailed(), "Nothing was swapped yet")
        XCTAssertEqual(present.replacement.applyAtLaunch(), .imported)
        XCTAssertTrue(present.replacement.launchFailed())
        XCTAssertEqual(try present.contents(), before.0)
        XCTAssertEqual(present.preferences(), before.1)
        XCTAssertEqual(present.replacement.applyAtLaunch(), .putBack)
        XCTAssertEqual(present.replacement.applyAtLaunch(), .nothing)
        XCTAssertFalse(present.replacement.launchFailed())
    }

    func testUndoBringsBackCopiesAShorterRetentionExpired() throws {
        let present = try inUse(copiedAt: Date().addingTimeInterval(-10 * 86_400))
        try importing(export(configured()), into: present)
        XCTAssertEqual(try ClipboardHistoryStore(fileURL: present.files.clipboardHistoryFile).query().entries.map(\.text), [],
                       "The imported configuration keeps copies for a week")
        try present.replacement.scheduleUndo()
        XCTAssertEqual(present.replacement.applyAtLaunch(), .undone)
        XCTAssertEqual(try ClipboardHistoryStore(fileURL: present.files.clipboardHistoryFile).query().entries.map(\.text), ["mycopy"])
    }

    func testCallingOffTheRelaunchForgetsTheImportAndKeepsUndo() throws {
        let file = try export(configured())
        let present = try inUse()
        let before = (try present.contents(), present.preferences())
        try present.replacement.schedule(stage(file, in: present))
        XCTAssertEqual(present.defaults.stringArray(forKey: InterfaceLanguageModel.appleLanguagesKey), ["zh-Hans"],
                       "macOS reads the language before the next launch can set it")
        present.replacement.cancelScheduled()
        XCTAssertEqual(try present.contents(), before.0)
        XCTAssertEqual(present.preferences(), before.1)
        XCTAssertEqual(present.replacement.applyAtLaunch(), .nothing)

        try importing(file, into: present)
        let imported = try present.contents()
        try present.replacement.scheduleUndo()
        present.replacement.discardUndo()
        present.replacement.cancelScheduled()
        XCTAssertNotNil(present.replacement.undoableImportDate)
        XCTAssertEqual(try present.contents(), imported)
        XCTAssertEqual(present.defaults.stringArray(forKey: InterfaceLanguageModel.appleLanguagesKey), ["zh-Hans"])
        XCTAssertEqual(present.replacement.applyAtLaunch(), .nothing, "Undo lasts until Spinnet quits")
        XCTAssertNil(present.replacement.undoableImportDate)
    }

    func testTheLaunchersExportAndImport() throws {
        let source = try configured()
        let file = root.appendingPathComponent("cli.spinnetconfig")
        XCTAssertEqual(DevelopmentConfigurationTransfer.runIfRequested(arguments: ["app", "--export-configuration", file.path],
                                                                       dataDirectory: source.folder, defaults: source.defaults), 0)
        let present = try inUse()
        XCTAssertEqual(DevelopmentConfigurationTransfer.runIfRequested(arguments: ["app", "--import-configuration", file.path],
                                                                       dataDirectory: present.folder, defaults: present.defaults), 0)
        try assertHoldsTheSourcesConfiguration(present)
        XCTAssertFalse(present.files.exists("Configuration Import"))
        XCTAssertEqual(DevelopmentConfigurationTransfer.runIfRequested(arguments: ["app", "--import-configuration", file.path + ".absent"],
                                                                       dataDirectory: present.folder, defaults: present.defaults), 1)
        XCTAssertNil(DevelopmentConfigurationTransfer.runIfRequested(arguments: ["app"], dataDirectory: root, defaults: present.defaults))
    }
}

final class SavedPreferencesTests: XCTestCase {
    /// A key in neither list would silently be missing from every exported
    /// configuration.
    func testEverySavedPreferenceTravelsOrStays() throws {
        let sources = TestRepository.root.appendingPathComponent("Sources", isDirectory: true)
        let declared = try NSRegularExpression(pattern: #"static let (\w*[kK]ey)(?:: String)? = "([^"\\]+)""#)
        let keysEnum = try NSRegularExpression(pattern: #"enum Keys \{([^}]*)\}"#)
        let member = try NSRegularExpression(pattern: #"static let (\w+) = "([^"\\]+)""#)
        let literal = try NSRegularExpression(pattern: #"[dD]efaults\??\.[\w]+\([^)\n]*?forKey: "([^"\\]+)""#)
        let classified = Set(SavedPreferences.travelling.keys).union(SavedPreferences.staysOnThisMac)
        XCTAssertTrue(SavedPreferences.staysOnThisMac.isDisjoint(with: SavedPreferences.travelling.keys))
        // Not preferences of Spinnet's.
        let others: Set<String> = ["lightSweep", "com.apple.trackpad.scaling", "settings.developer-page-revealed"]
        var found = Set<String>()
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            func matches(_ expression: NSRegularExpression, in text: String, group: Int) -> [String] {
                expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).map {
                    String(text[Range($0.range(at: group), in: text)!])
                }
            }
            let keys = matches(declared, in: text, group: 2) + matches(literal, in: text, group: 1)
                + matches(keysEnum, in: text, group: 1).flatMap { matches(member, in: $0, group: 2) }
            for key in keys where !others.contains(key) {
                found.insert(key)
                XCTAssertTrue(classified.contains(key), "\(file.lastPathComponent) saves \"\(key)\": add it to "
                    + "SavedPreferences.travelling if an exported configuration should carry it, or to staysOnThisMac")
            }
        }
        XCTAssertEqual(classified.subtracting(found).filter { !$0.hasPrefix("SU") }, [], "No source saves these any more")
    }
}
#endif
