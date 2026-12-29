#if DEBUG
import AppKit
import SpinnetCore
import SpinnetTestSupport
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

@MainActor
final class ConfigurationTransferTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        _ = NSApplication.shared
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ConfigurationTransfer-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    /// A configuration file with three Plugins, eight Slots and collecting on.
    private func exportedFile() throws -> URL {
        let file = root.appendingPathComponent("My Menu.spinnetconfig")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        let source = root.appendingPathComponent("Source", isDirectory: true), packages = root.appendingPathComponent("Packages", isDirectory: true)
        try FileManager.default.createDirectory(at: packages, withIntermediateDirectories: true)
        for name in ["Keep Awake", "Screenshot", "Translator"] {
            let package = try OfficialPluginFixtures.named(name).rootURL
            try FileManager.default.copyItem(at: package, to: packages.appendingPathComponent(package.lastPathComponent))
        }
        let defaults = TestDefaults.open(TestDefaults.suite("ConfigurationTransfer"))
        XCTAssertFalse(try DevelopmentPluginInstall(dataDirectory: source, defaults: defaults).installPackages(in: packages).failed)
        try HostConfigurationStore(fileURL: source.appendingPathComponent("configuration.json"))
            .save(HostConfiguration(actions: [], menu: MenuConfiguration(slots: Array(repeating: .empty, count: 8))))
        try ClipboardHistoryStore.saveSettings(ClipboardHistorySettings(enabled: true, paused: false, retentionDays: 7, excludedApplications: []),
                                               at: SavedDataFiles(directory: source).clipboardHistoryFile)
        var exporter = ConfigurationExporter(dataDirectory: source, defaults: defaults)
        exporter.now = { Date(timeIntervalSince1970: 1_798_538_400) }
        exporter.spinnetVersion = "1.0.0"
        try exporter.export(to: file)
        return file
    }

    private func makeSettings() throws -> SettingsWindowController {
        let controller = SettingsWindowController(editor: try makeEditor(),
                                                  defaults: TestDefaults.open(TestDefaults.suite("ConfigurationTransfer")),
                                                  loginItem: GeneralPageLoginItem())
        controller.model.configurationTransfer.dataDirectory = root.appendingPathComponent("Present", isDirectory: true)
        return controller
    }

    private func wait(_ transfer: ConfigurationTransferModel, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(10)
        while transfer.isBusy, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertFalse(transfer.isBusy, line: line)
    }

    private func read(_ file: URL, into transfer: ConfigurationTransferModel) throws -> PendingConfigurationImport {
        transfer.read(file)
        wait(transfer)
        return try XCTUnwrap(transfer.pendingImport)
    }

    private func rows(of model: SettingsWindowModel) throws -> ConfigurationTransferRowsView {
        let page = GeneralSettingsPageView(model: model)
        return try XCTUnwrap(page.generalDescendants(of: ConfigurationTransferRowsView.self).first)
    }

    private func texts(in view: NSView) -> [String] {
        view.generalDescendants(of: HostLabel.self).filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.text)
    }

    func testExportingSavesTheFileAndOffersToShowIt() throws {
        let model = try makeSettings().model, transfer = model.configurationTransfer
        var shown: [URL] = []
        let destination = root.appendingPathComponent("Exported.spinnetconfig")
        transfer.showInFinder = { shown.append($0) }
        transfer.askForDestination = { nil }
        transfer.export()
        XCTAssertFalse(transfer.isBusy)
        transfer.askForDestination = { destination }
        transfer.export()
        XCTAssertTrue(transfer.isBusy)
        wait(transfer)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(model.undo.shown?.title, "Exported Configuration")
        model.undo.shownAction?.performClick(nil)
        XCTAssertEqual(shown, [destination])

        transfer.askForDestination = { self.root.appendingPathComponent("absent/Exported.spinnetconfig") }
        transfer.export()
        wait(transfer)
        XCTAssertEqual(transfer.problem, .notExported)
        let rows = try rows(of: model)
        rows.update()
        XCTAssertTrue(texts(in: rows).contains("The file could not be saved."))
        XCTAssertEqual(ConfigurationTransferModel.fileName(on: Date(timeIntervalSince1970: 1_798_538_400)), "Spinnet 2026-12-29")
    }

    func testAgreeingToAnImportSchedulesItAndRelaunches() throws {
        let model = try makeSettings().model, transfer = model.configurationTransfer
        model.openWelcomeGuide()
        var cancel: (() -> Void)?
        transfer.relaunch = { cancel = $0; return true }
        let directory = try XCTUnwrap(transfer.dataDirectory)
        let replacement = ConfigurationReplacement(dataDirectory: directory, defaults: TestDefaults.open(TestDefaults.suite("ConfigurationTransfer")))
        let file = try exportedFile()

        let first = try read(file, into: transfer)
        transfer.cancelImport()
        XCTAssertNil(transfer.pendingImport)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.configuration.folder.path))
        XCTAssertNil(cancel)
        XCTAssertTrue(model.welcomeGuide.isPresented)

        _ = try read(file, into: transfer)
        transfer.confirmImport()
        XCTAssertNil(transfer.pendingImport)
        XCTAssertFalse(model.welcomeGuide.isPresented, "The next launch would continue the guide over the imported configuration")
        XCTAssertTrue(FileManager.default.fileExists(atPath: ConfigurationReplacement.folder(in: directory).path))
        transfer.read(file)
        XCTAssertFalse(transfer.isBusy, "Another file would replace the one the relaunch imports")
        try XCTUnwrap(cancel)()
        XCTAssertFalse(FileManager.default.fileExists(atPath: ConfigurationReplacement.folder(in: directory).path),
                       "A relaunch the user called off imports nothing later")

        transfer.relaunch = { _ in false }
        _ = try read(file, into: transfer)
        transfer.confirmImport()
        XCTAssertEqual(transfer.problem, .notImported)
        XCTAssertEqual(replacement.applyAtLaunch(), .nothing)

        transfer.relaunch = { _ in true }
        _ = try read(file, into: transfer)
        transfer.confirmImport()
        XCTAssertEqual(replacement.applyAtLaunch(), .imported)
        replacement.launchSucceeded()
        let relaunched = try makeSettings().model
        relaunched.configurationTransfer.relaunch = { _ in true }
        try checkUndo(in: relaunched, replacement)
    }

    private func checkUndo(in model: SettingsWindowModel, _ replacement: ConfigurationReplacement) throws {
        let transfer = model.configurationTransfer
        transfer.refreshUndo()
        XCTAssertNotNil(transfer.importedAt)
        let rows = try rows(of: model)
        rows.update()
        XCTAssertFalse(rows.undoImport.isHidden)
        transfer.tell(.imported)
        XCTAssertEqual(model.undo.shown?.title, "Imported Configuration")
        model.undo.shownAction?.performClick(nil)
        XCTAssertEqual(replacement.applyAtLaunch(), .undone)
        transfer.tell(.putBack)
        XCTAssertEqual(model.undo.shown?.title, "Import Failed")
        XCTAssertEqual(model.undo.shown?.detail, "Your earlier configuration is back.")
    }

    func testAFileThatCannotBeUsedSaysWhyAndClearsOnTheNext() throws {
        let model = try makeSettings().model, transfer = model.configurationTransfer
        let rows = try rows(of: model)
        let damaged = root.appendingPathComponent("damaged.spinnetconfig")
        try Data("nothing".utf8).write(to: damaged)
        transfer.read(damaged)
        wait(transfer)
        rows.update()
        XCTAssertTrue(texts(in: rows).contains("The file is damaged. Nothing was changed."))
        XCTAssertTrue(rows.checkForUpdates.isHidden)

        let newer = root.appendingPathComponent("newer", isDirectory: true)
        try FileManager.default.createDirectory(at: newer, withIntermediateDirectories: true)
        try Data(#"{"format_version": 2}"#.utf8).write(to: newer.appendingPathComponent("manifest.json"))
        transfer.read(newer)
        wait(transfer)
        rows.update()
        XCTAssertTrue(texts(in: rows).contains("It needs a newer Spinnet. Nothing was changed."))
        XCTAssertFalse(rows.checkForUpdates.isHidden)

        _ = try read(try exportedFile(), into: transfer)
        rows.update()
        XCTAssertNil(transfer.problem)
        XCTAssertTrue(rows.checkForUpdates.isHidden)
    }

    func testTheSheetSaysWhatIsReplacedAllowedAndMissingInBothLanguages() throws {
        let model = try makeSettings().model
        model.configurationTransfer.kept = { _ in KeptOnThisMac(clipboardEntries: 128, credentials: 2, isActivated: true) }
        let pending = try read(try exportedFile(), into: model.configurationTransfer)
        let sheet = ConfigurationImportSheetViewController(pending, onCancel: {}, onImport: {})
        let shown = texts(in: sheet.view)
        for text in ["Import Configuration?", "Exported on December 29, 2026 from Spinnet 1.0.0", "8 Slots", "3, with their settings and data",
                     "Starts to collect what you copy", "128 entries", "Activated", "Translator", "Keep Awake"] {
            XCTAssertTrue(shown.contains(text), "\(text) in \(shown)")
        }
        assertControlsAreNamed(in: sheet.view, "import")
        let names = try ["Keep Awake", "Screenshot", "Translator"].map { try OfficialPluginFixtures.named($0).manifest.name }
        try HostLocalization.withLanguage(.simplifiedChinese) {
            let sheet = ConfigurationImportSheetViewController(pending, onCancel: {}, onImport: {})
            let own = texts(in: sheet.view).filter { ["导入配置？", "8 个槽位", "开始收集你拷贝的内容", "128 个条目"].contains($0) }
            XCTAssertEqual(own.count, 4)
            let rows = try rows(of: model)
            rows.update()
            XCTAssertEqual(texts(in: rows).map { LocalizedSurfaces.removing(names, from: $0) }
                .filter(LocalizedSurfaces.containsUntranslatedEnglish), [])
            XCTAssertTrue(ConfigurationTransferRowsView.importedText(Date()).hasPrefix("今天"))
        }
        XCTAssertTrue(ConfigurationTransferRowsView.importedText(Date()).hasPrefix("Imported today at "))
    }

    func testAnOpenedFileShowsItsSheetOverTheWelcomeGuide() throws {
        let controller = try makeSettings()
        let window = try XCTUnwrap(controller.window)
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        func shows<Content: NSViewController>(_ type: Content.Type) -> Bool {
            let deadline = Date().addingTimeInterval(5)
            // An offscreen window's sheet has a parent but is not attached.
            func isShown() -> Bool {
                NSApp.windows.contains { $0.sheetParent === window && $0.isVisible && $0.contentViewController is Content }
            }
            while !isShown(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            return isShown()
        }
        controller.present()
        controller.model.openWelcomeGuide()
        XCTAssertTrue(shows(WelcomeGuideSheetViewController.self))
        controller.importConfiguration(try exportedFile())
        XCTAssertEqual(controller.model.page, .general)
        XCTAssertTrue(shows(ConfigurationImportSheetViewController.self))
        controller.model.configurationTransfer.cancelImport()
        XCTAssertTrue(shows(WelcomeGuideSheetViewController.self))
    }

    /// Set CONFIGURATION_PICTURES to a folder to see the rows and the sheet.
    func testPictures() throws {
        guard let folder = ProcessInfo.processInfo.environment["CONFIGURATION_PICTURES"] else { throw XCTSkip("Set CONFIGURATION_PICTURES") }
        let model = try makeSettings().model, transfer = model.configurationTransfer
        func save(_ view: NSView, _ size: NSSize, _ name: String) throws {
            let stage = GeneralTwinStage(view, size: size)
            let window = HostWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = stage
            defer { window.close() }
            stage.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            try XCTUnwrap(try render(stage).representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        let page = NSSize(width: 1036, height: 900)
        try save(GeneralSettingsPageView(model: model), page, "general")
        transfer.read(root)
        wait(transfer)
        try save(GeneralSettingsPageView(model: model), page, "damaged")
        for language in [InterfaceLanguage.english, .simplifiedChinese] {
            try HostLocalization.withLanguage(language) {
                for kept in [KeptOnThisMac(), KeptOnThisMac(clipboardEntries: 128, credentials: 2, isActivated: true)] {
                    transfer.kept = { _ in kept }
                    let pending = try read(try exportedFile(), into: transfer)
                    let sheet = ConfigurationImportSheetViewController(pending, onCancel: {}, onImport: {})
                    try save(sheet.view, sheet.view.intrinsicContentSize, "sheet-\(language.rawValue)-\(kept.isActivated)")
                }
            }
        }
    }
}
#endif
