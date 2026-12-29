import AppKit
import SpinnetCore
import SpinnetWindowing
import UniformTypeIdentifiers

struct KeptOnThisMac: Equatable {
    var clipboardEntries = 0
    var credentials = 0
    var isActivated = false
}

struct PendingConfigurationImport: Equatable {
    fileprivate let id = UUID()
    let configuration: StagedConfiguration
    let kept: KeptOnThisMac

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

/// Export and import in General. An import only takes effect in the next
/// launch, so agreeing to one relaunches Spinnet.
final class ConfigurationTransferModel: ObservableObject {
    enum Problem: Equatable { case notExported, damaged, needsNewerSpinnet, notImported }

    @Published private(set) var isBusy = false
    @Published private(set) var problem: Problem?
    @Published private(set) var pendingImport: PendingConfigurationImport?
    /// When the configuration in use was imported, while that can be undone.
    @Published private(set) var importedAt: Date?

    var dataDirectory: URL? { didSet { refreshUndo() } }
    var undo: HostUndoPresenter?
    var hasSecret: (PluginID, String) -> Bool = { _, _ in false }
    var kept: ([PluginManifest]) -> KeptOnThisMac = { _ in KeptOnThisMac() }
    /// False when Spinnet cannot open itself again.
    var relaunch: (_ onCancel: @escaping () -> Void) -> Bool = HostRelaunch.relaunch(onCancel:)
    var willImport: () -> Void = {}
    var showInFinder: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }

    var askForDestination: () -> URL? = {
        let panel = HostDialogs.makeSavePanel()
        panel.title = localized("Export Configuration")
        panel.message = localized("Plugin credentials, Clipboard History and your activation are not in the file.")
        panel.prompt = localized("Export")
        panel.nameFieldStringValue = ConfigurationTransferModel.fileName(on: Date())
        panel.allowedContentTypes = ConfigurationTransferModel.contentTypes
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
    var askForFile: () -> URL? = {
        let panel = HostDialogs.makeOpenPanel()
        panel.title = localized("Import Configuration")
        panel.prompt = localized("Import")
        panel.allowedContentTypes = ConfigurationTransferModel.contentTypes
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    private let defaults: UserDefaults
    private var isRelaunching = false

    init(defaults: UserDefaults) { self.defaults = defaults }

    static var contentTypes: [UTType] {
        [UTType(filenameExtension: ConfigurationFile.pathExtension, conformingTo: .data)].compactMap { $0 }
    }

    static func fileName(on date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "Spinnet \(formatter.string(from: date))" // Not localized: a file name
    }

    private var replacement: ConfigurationReplacement? {
        dataDirectory.map { ConfigurationReplacement(dataDirectory: $0, defaults: defaults) }
    }

    func refreshUndo() { importedAt = replacement?.undoableImportDate }

    // MARK: Export

    func export() {
        guard let dataDirectory, !isBusy, let destination = askForDestination() else { return }
        let exporter = ConfigurationExporter(dataDirectory: dataDirectory, defaults: defaults)
        work({ try exporter.export(to: destination) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                undo?.suggest(localized("Exported Configuration"), symbol: nil, action: localized("Show in Finder")) { [showInFinder] in
                    showInFinder(destination)
                }
            case .failure(let error):
                HostLog.lifecycle.error("The configuration could not be exported: \(error.localizedDescription, privacy: .private)")
                problem = .notExported
            }
        }
    }

    // MARK: Import

    func chooseFile() {
        guard !isBusy, let file = askForFile() else { return }
        read(file)
    }

    func read(_ file: URL) {
        // Reading would replace what the relaunch is about to import.
        guard let dataDirectory, !isBusy, !isRelaunching else { return }
        cancelImport()
        let importer = ConfigurationImporter(dataDirectory: dataDirectory, defaults: defaults, hasSecret: hasSecret)
        work({ try importer.stage(file) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let configuration):
                pendingImport = PendingConfigurationImport(configuration: configuration, kept: kept(configuration.plugins))
            case .failure(let error):
                HostLog.lifecycle.error("The configuration could not be read: \(String(describing: error), privacy: .private)")
                switch error as? ConfigurationFileError {
                case .damaged: problem = .damaged
                case .needsNewerSpinnet: problem = .needsNewerSpinnet
                case nil: problem = .notImported
                }
            }
        }
    }

    func cancelImport() {
        pendingImport?.configuration.discard()
        pendingImport = nil
    }

    func confirmImport() {
        guard let pendingImport else { return }
        self.pendingImport = nil
        willImport()
        relaunchAfter { try $0.schedule(pendingImport.configuration) }
    }

    func undoImport() {
        relaunchAfter { try $0.scheduleUndo() }
    }

    private func relaunchAfter(_ schedule: (ConfigurationReplacement) throws -> Void) {
        guard let replacement, !isRelaunching else { return }
        isRelaunching = true
        let cancel = { [weak self] in
            self?.isRelaunching = false
            replacement.cancelScheduled()
            self?.refreshUndo()
        }
        do {
            try schedule(replacement)
            guard relaunch(cancel) else { throw CocoaError(.featureUnsupported) }
        } catch {
            HostLog.lifecycle.error("Spinnet could not relaunch with another configuration: \(error.localizedDescription, privacy: .private)")
            cancel()
            problem = .notImported
        }
    }

    private func work<Value>(_ work: @escaping () throws -> Value, then finish: @escaping (Result<Value, Error>) -> Void) {
        isBusy = true
        problem = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result(catching: work)
            DispatchQueue.main.async {
                self?.isBusy = false
                finish(result)
            }
        }
    }

    // MARK: After a relaunch

    func tell(_ outcome: ConfigurationReplacement.LaunchOutcome) {
        switch outcome {
        case .nothing, .undone: break
        case .imported:
            undo?.offer(localized("Imported Configuration"), HostUndoSteps(undo: { [weak self] in self?.undoImport() }))
        case .putBack:
            undo?.tell(localized("Import Failed"), detail: localized("Your earlier configuration is back."), for: HostUndoPresenter.duration)
        }
    }
}
