import Foundation

public enum HomebrewCommandArguments {
    public static let commands: Set<String> = ["list", "outdated", "search", "info", "update", "upgrade", "install", "uninstall", "adopt", "services", "tap", "untap", "doctor", "cleanup", "autoremove", "config", "version"]

    public static func arguments(_ input: [String: JSONValue]) throws -> [String] {
        func invalid() -> PluginHostServiceError { .invalidInput("Homebrew accepts a reviewed command and only its package, kind or service action; never shell text, argv, paths or environment") }
        guard case .string(let command)? = input["command"], commands.contains(command) else { throw invalid() }
        let package: String?
        if let value = input["package"] {
            guard case .string(let text) = value, !text.isEmpty, text.utf8.count <= 200,
                  !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw invalid() }
            package = text
        } else { package = nil }
        var allowed: Set<String> = ["command"], result = [command == "version" ? "--version" : command]
        let packageCommands: Set<String> = ["list", "outdated", "search", "info", "upgrade", "install", "uninstall"]
        if packageCommands.contains(command) {
            allowed.formUnion(["package", "kind"])
            if let kind = input["kind"] {
                guard case .string(let name) = kind, ["formula", "cask"].contains(name) else { throw invalid() }
                result.append("--" + name)
            }
        } else if ["tap", "untap", "adopt", "services"].contains(command) { allowed.insert("package") }
        if command == "services" {
            allowed.insert("action")
            let action: String
            if let value = input["action"] {
                guard case .string(let text) = value, ["list", "start", "stop", "restart", "info"].contains(text) else { throw invalid() }
                action = text
            } else { action = "list" }
            if action != "list", package == nil { throw invalid() }
            if action == "list", package != nil { throw invalid() }
            result.append(action)
        }
        guard Set(input.keys).isSubset(of: allowed) else { throw invalid() }
        if ["install", "uninstall", "adopt", "search", "info", "untap"].contains(command), package == nil { throw invalid() }
        if let package {
            if command != "search" {
                let pattern = ["tap", "untap"].contains(command)
                    ? #"^[a-z0-9][a-z0-9_.-]*/[a-z0-9][a-z0-9_.-]*$"#
                    : #"^(?:[a-z0-9][a-z0-9_.-]*/[a-z0-9][a-z0-9_.-]*/)?[a-z0-9][a-z0-9+_.@-]*$"#
                guard package.range(of: pattern, options: .regularExpression) != nil else { throw invalid() }
            }
            if command == "adopt" { result = ["install", "--cask", "--adopt"] }
            result += ["--", package]
        }
        return result
    }

}
