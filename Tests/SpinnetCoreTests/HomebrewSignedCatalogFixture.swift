import Foundation
@testable import SpinnetCore
@testable import SpinnetReviewedTools

/// Retained cryptographic/worker regressions use independently verified cached
/// publisher bytes, without loading the installed Homebrew Ruby implementation.
/// Missing evidence is an error, not an implicit opt-in or a new skipped test.
enum HomebrewSignedCatalogFixture {
    private static let held: Result<HomebrewSignedCaskCatalog.Evidence, Error> = Result {
        let versions = [13: "ventura", 14: "sonoma", 15: "sequoia", 26: "tahoe", 27: "golden_gate"]
        guard let system = versions[ProcessInfo.processInfo.operatingSystemVersion.majorVersion] else {
            throw PluginHostServiceError.unavailable("No cached publisher fixture name for this macOS")
        }
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif
        let url = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Caches/Homebrew/api/internal/packages.\(architecture)_\(system).jws.json")
        return try HomebrewSignedCaskCatalog.load(url)
    }

    static func snapshot(_ token: String, languages: [String] = []) throws -> HomebrewPrivilegeMetadata.Snapshot {
        let configuration = try HomebrewSignedCaskCatalog.Configuration(languages: languages,
            home: URL(fileURLWithPath: NSHomeDirectory()), prefix: URL(fileURLWithPath: "/opt/homebrew"),
            appDirectory: URL(fileURLWithPath: "/Applications"))
        return try HomebrewPrivilegeMetadata.Snapshot(evidence: held.get(), token: token, configuration: configuration)
    }

    /// A vendor program that a cask with a publisher checksum runs as root to
    /// uninstall itself, and where the download holds it.
    struct RemovalTool {
        let token: String
        let executable: String
        let member: String
    }

    /// Every such program in the catalogue. The catalogue is this Mac's own
    /// and follows Homebrew's updates, so a test finds a cask by what it
    /// declares: a named one can stop declaring it with any release.
    static let removalTools: Result<[RemovalTool], Error> = Result {
        let evidence = try held.get()
        let envelope = try JSONSerialization.jsonObject(with: evidence.envelope) as? [String: Any]
        let payload = try JSONSerialization.jsonObject(with: Data(((envelope?["payload"] as? String) ?? "").utf8)) as? [String: Any]
        let casks = (payload?["casks"] as? [String: [String: Any]]) ?? [:]
        let applications = "/Applications/"
        return try casks.keys.sorted().flatMap { token -> [RemovalTool] in
            guard let artifacts = casks[token]?["raw_artifacts"] as? [[Any]],
                  artifacts.contains(where: { $0.first as? String == ":uninstall" && "\($0)".contains(":script") }) else { return [] }
            let metadata = try snapshot(token).metadata
            guard case .string(let checksum)? = metadata["sha256"], checksum.count == 64,
                  case .array(let declared)? = metadata["artifacts"] else { return [] }
            let apps = declared.compactMap { artifact -> String? in
                guard case .array(let values)? = artifact.value(atPointer: "/app"), values.count == 1, case .string(let app)? = values.first else { return nil }
                return app
            }
            return declared.flatMap { artifact -> [RemovalTool] in
                guard case .array(let steps)? = artifact.value(atPointer: "/uninstall") else { return [] }
                return steps.compactMap { step in
                    guard step.value(atPointer: "/script/sudo") == .bool(true),
                          case .string(let executable)? = step.value(atPointer: "/script/executable") else { return nil }
                    if !executable.hasPrefix("/") { return RemovalTool(token: token, executable: executable, member: executable) }
                    let installed = apps.first { executable.hasPrefix(applications + $0 + "/") }
                    return installed.map { _ in RemovalTool(token: token, executable: executable, member: String(executable.dropFirst(applications.count))) }
                }
            }
        }
    }
}
