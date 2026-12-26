import SpinnetCore
import Foundation

extension HomebrewReadProfile {
    static func executeReadCancellable(_ executable: URL, _ arguments: [String],
                                      _ environment: [String: String], _ deadline: Date,
                                      _ cancellation: HostFetchedSections.Cancellation) throws -> HomebrewReadOutput {
        let commands: Set<String> = ["--version", "info", "outdated", "search", "list", "tap", "tap-info", "services", "doctor", "trust", "config", "--prefix", "--cellar", "--caskroom"]
        let previews: Set<String> = ["install", "upgrade", "autoremove", "link", "unlink"]
        guard let command = arguments.first,
              commands.contains(command) || (previews.contains(command) && arguments.contains("--dry-run")) else {
            throw PluginHostServiceError.invalidInput("Unsupported Homebrew read command")
        }
        guard ["info", "outdated", "search", "list", "tap", "tap-info", "trust", "services", "install", "upgrade", "autoremove", "link", "unlink"].contains(command) else {
            return try executeBounded(executable, arguments, environment, deadline, cancellation,
                                      stdoutLimit: ReviewedToolReads.stdoutBytes, readOnly: true)
        }
        let cache = try HomebrewReadCache(environment: environment, deadline: deadline, cancellation: cancellation)
        var isolatedEnvironment = environment
        isolatedEnvironment["HOMEBREW_CACHE"] = cache.directory.path
        return try withExtendedLifetime(cache) {
            try executeBounded(executable, arguments, isolatedEnvironment, deadline, cancellation,
                               stdoutLimit: ReviewedToolReads.stdoutBytes, readOnly: true, writableCache: cache.directory)
        }
    }
}
