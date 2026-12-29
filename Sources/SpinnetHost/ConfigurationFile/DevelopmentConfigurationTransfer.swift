#if DEBUG
import Foundation
import SpinnetCore

/// The launcher's export and import, for tests and trials. Import only after
/// quitting any running Host, which would write its own data back. Naming the
/// file agrees to everything the file says was agreed to.
struct DevelopmentConfigurationTransfer {
    static let exportArgument = "--export-configuration" // Not localized: a launcher argument
    static let importArgument = "--import-configuration" // Not localized: a launcher argument

    let dataDirectory: URL
    let defaults: UserDefaults

    func importConfiguration(_ source: URL) throws -> DevelopmentPluginInstall.Report {
        let staged = try ConfigurationImporter(dataDirectory: dataDirectory, defaults: defaults).stage(source)
        let replacement = ConfigurationReplacement(dataDirectory: dataDirectory, defaults: defaults)
        try replacement.schedule(staged)
        guard replacement.applyAtLaunch() == .imported else {
            throw HostCommandError.failed("The import failed; the earlier configuration is back") // Not localized: launcher terminal output
        }
        replacement.launchSucceeded()
        replacement.discardUndo()
        var report = DevelopmentPluginInstall.Report()
        report.lines = ["imported the configuration of Spinnet \(staged.spinnetVersion)"] // Not localized: launcher terminal output
            + staged.plugins.map { "\($0.id.rawValue) \($0.version)" }
            + staged.access.map { "\($0.manifest.id.rawValue) now allows " // Not localized: launcher terminal output
                + ($0.requestedAccess.map(\.rawValue) + $0.addedHTTPSHosts).joined(separator: ", ") }
            + staged.credentialsToEnter.map { "\($0.plugin.id.rawValue) needs its credentials" } // Not localized: launcher terminal output
            + staged.refusedPlugins.map { "refused \($0.id.rawValue): \($0.reason)" } // Not localized: launcher terminal output
        report.failed = !staged.refusedPlugins.isEmpty
        return report
    }

    static func runIfRequested(arguments: [String], dataDirectory: URL, defaults: UserDefaults = .standard) -> Int32? {
        guard let index = arguments.firstIndex(where: { [exportArgument, importArgument].contains($0) }) else { return nil }
        guard index + 1 < arguments.count else {
            FileHandle.standardError.write(Data("\(arguments[index]) needs a file\n".utf8)) // Not localized: launcher terminal output
            return 64
        }
        let file = URL(fileURLWithPath: arguments[index + 1])
        do {
            if arguments[index] == exportArgument {
                try ConfigurationExporter(dataDirectory: dataDirectory, defaults: defaults).export(to: file)
                print("exported the configuration to \(file.path)") // Not localized: launcher terminal output
                return 0
            }
            let report = try DevelopmentConfigurationTransfer(dataDirectory: dataDirectory, defaults: defaults).importConfiguration(file)
            print(report.lines.joined(separator: "\n"))
            return report.failed ? 1 : 0
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8)) // Not localized: launcher terminal output
            return 1
        }
    }
}
#endif
