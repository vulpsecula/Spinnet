import Foundation
import Darwin

public struct AppScriptDeclaration: Codable, Equatable, Sendable {
    public static let retiredScopeRefusal = ConfigurationError.invalidManifest("operation_families has been retired; declare app_scripts")
    /// What the user reads about an installed Plugin that still declares it.
    public static let retiredScopeReason = "This version no longer works with Spinnet. Update it, or install its current version from the Marketplace."
    public let id: String
    public let file: String
    public let bundleID: String
    public let commandIDs: [CommandID]?
    public let launchesApp: Bool

    private enum CodingKeys: String, CodingKey {
        case id, file
        case bundleID = "bundle_id"
        case commandIDs = "command_ids"
        case launchesApp = "launches_app"
    }

    public init(id: String, file: String, bundleID: String, commandIDs: [CommandID]? = nil, launchesApp: Bool = false) {
        self.id = id
        self.file = file
        self.bundleID = Self.canonicalBundleID(bundleID)
        self.commandIDs = commandIDs
        self.launchesApp = launchesApp
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: JSONValue].self)
        guard Set(raw.keys).isSubset(of: ["id", "file", "bundle_id", "command_ids", "launches_app"]) else {
            throw ConfigurationError.invalidManifest("Unknown App Script member")
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try container.decode(String.self, forKey: .id),
                  file: try container.decode(String.self, forKey: .file),
                  bundleID: try container.decode(String.self, forKey: .bundleID),
                  commandIDs: container.contains(.commandIDs) ? try container.decode([CommandID].self, forKey: .commandIDs) : nil,
                  launchesApp: container.contains(.launchesApp) ? try container.decode(Bool.self, forKey: .launchesApp) : false)
    }

    /// macOS takes bundle IDs without regard to case, so two are the same App
    /// when these are equal.
    public static func canonicalBundleID(_ value: String) -> String {
        value.unicodeScalars.allSatisfy(\.isASCII) ? value.lowercased() : value
    }

    public static func validBundleID(_ value: String) -> Bool {
        value.utf8.count <= 255 && value.range(of: #"\A[A-Za-z0-9._-]+\z"#, options: .regularExpression) != nil
    }

    private var components: [String] { file.components(separatedBy: "/") }

    static func validate(_ manifest: PluginManifest) throws {
        guard !manifest.appScripts.isEmpty else { return }
        guard let scope = manifest.scope(for: .controlExternalApp),
              Set(manifest.appScripts.map(\.id)).count == manifest.appScripts.count else {
            throw ConfigurationError.invalidManifest("App Scripts need unique IDs and a control_external_app scope")
        }
        for script in manifest.appScripts {
            let commands = script.commandIDs ?? scope.commandIDs.filter { manifest.command($0)?.execution == .javascript }
            guard !script.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, script.file.hasSuffix(".applescript"),
                  script.components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\0") }),
                  validBundleID(script.bundleID), !RefusedApps.contains(script.bundleID),
                  scope.externalApps.contains(where: { $0.bundleID == script.bundleID && $0.scripting }),
                  !commands.isEmpty, Set(commands).count == commands.count,
                  commands.allSatisfy({ scope.commandIDs.contains($0) && manifest.command($0)?.execution == .javascript }) else {
                throw ConfigurationError.invalidManifest("Invalid App Script declaration")
            }
        }
        for command in manifest.commands {
            let targets = Dictionary(grouping: manifest.scripts(for: command.id), by: \.bundleID)
            guard targets.values.allSatisfy({ Set($0.map(\.launchesApp)).count == 1 }) else {
                throw ConfigurationError.invalidManifest("App Scripts disagree about launching an App for a Command")
            }
        }
    }

    // Walk using directory descriptors so changing a path component cannot
    // redirect admission through a symbolic link.
    static func readSources(_ scripts: [Self], in root: URL) throws -> [String: String] {
        guard !scripts.isEmpty else { return [:] }
        let directory = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw ConfigurationError.invalidManifest("App Script package is unreadable") }
        defer { close(directory) }
        return try Dictionary(uniqueKeysWithValues: scripts.map { script in
            var parent = dup(directory)
            defer { close(parent) }
            for component in script.components.dropLast() {
                let next = openat(parent, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                close(parent)
                parent = next
                guard parent >= 0 else { throw ConfigurationError.invalidManifest("App Script path is unreadable") }
            }
            let fd = openat(parent, script.components.last!, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw ConfigurationError.invalidManifest("App Script is unreadable") }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 65536 else {
                throw ConfigurationError.invalidManifest("App Script must be UTF-8 source of at most 64 KiB")
            }
            let bytes = try handle.read(upToCount: 65537) ?? Data()
            guard bytes.count <= 65536,
                  let source = String(data: bytes, encoding: .utf8) else {
                throw ConfigurationError.invalidManifest("App Script must be UTF-8 source of at most 64 KiB")
            }
            return (script.id, source)
        })
    }
}

public extension PluginManifest {
    func scripts(for commandID: CommandID) -> [AppScriptDeclaration] {
        guard command(commandID)?.execution == .javascript,
              scope(for: .controlExternalApp)?.commandIDs.contains(commandID) == true else { return [] }
        return appScripts.filter { $0.commandIDs?.contains(commandID) ?? true }
    }
}

public struct AppScriptCall {
    public let script: AppScriptDeclaration
    public let handler: String
    public let arguments: [JSONValue]

    public init(_ input: JSONValue, manifest: PluginManifest, commandID: CommandID) throws {
        guard case .object(let fields) = input, Set(fields.keys).isSubset(of: ["script", "handler", "arguments"]),
              case .string(let id)? = fields["script"], case .string(let handler)? = fields["handler"],
              handler.range(of: #"\A[A-Za-z][A-Za-z0-9_]{0,63}\z"#, options: .regularExpression) != nil,
              case .array(let arguments) = fields["arguments"] ?? .array([]), arguments.count <= 16,
              arguments.reduce(0, { $0 + Self.textBytes($1) }) <= ExternalAppBudgets.maximumRequestTextBytes else {
            throw PluginHostServiceError.invalidInput("Invalid App Script call")
        }
        guard let script = manifest.scripts(for: commandID).first(where: { $0.id == id }) else {
            throw PluginHostServiceError.capabilityScopeDenied(.controlExternalApp)
        }
        self.script = script
        self.handler = handler
        self.arguments = arguments
    }

    private static func textBytes(_ value: JSONValue) -> Int {
        switch value {
        case .string(let text): return text.utf8.count
        case .array(let list): return list.reduce(0) { $0 + textBytes($1) }
        case .object(let fields): return fields.reduce(0) { $0 + $1.key.utf8.count + textBytes($1.value) }
        default: return 0
        }
    }
}

public struct AppScriptServices {
    public var prepare: (String, Bool, ActionExecutionControl, () throws -> Void) throws -> Bool
    public var frontApp: () -> String?
    public var run: (AppScriptCall, String, ActionExecutionControl) throws -> JSONValue
    /// The repair shown when the named App is not installed.
    public var missingApp: (String) -> String

    public init(prepare: @escaping (String, Bool, ActionExecutionControl, () throws -> Void) throws -> Bool = { _, _, _, _ in false },
                frontApp: @escaping () -> String? = { nil },
                run: @escaping (AppScriptCall, String, ActionExecutionControl) throws -> JSONValue = { _, _, _ in
                    throw PluginHostServiceError.unavailable("App Scripts")
                },
                missingApp: @escaping (String) -> String = { "Install \($0) to use \($0) Commands" }) {
        self.prepare = prepare
        self.frontApp = frontApp
        self.run = run
        self.missingApp = missingApp
    }
}

public struct AppScriptRunnerHeader: Codable {
    public let bundleID: String
    public let appPath: String
    public init(bundleID: String, appPath: String) {
        self.bundleID = bundleID
        self.appPath = appPath
    }
}

public struct AppScriptRunnerRequest: Codable {
    public let source: String
    public let handler: String
    public let arguments: [JSONValue]
    public init(source: String, handler: String, arguments: [JSONValue]) {
        self.source = source
        self.handler = handler
        self.arguments = arguments
    }
}

public struct AppScriptRunnerAnswer: Codable {
    public let result: JSONValue?
    public let message: String?
    public let number: Int?
    private enum CodingKeys: String, CodingKey { case result, message, number }
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        if fields.contains(.result), !fields.contains(.message), !fields.contains(.number) {
            self.init(result: try fields.decode(JSONValue.self, forKey: .result))
        } else if fields.contains(.message), !fields.contains(.result) {
            self.init(message: try fields.decode(String.self, forKey: .message), number: try fields.decodeIfPresent(Int.self, forKey: .number))
        } else {
            throw PluginHostServiceError.failed("Invalid App Script answer")
        }
    }
    public init(result: JSONValue? = nil, message: String? = nil, number: Int? = nil) {
        self.result = result
        self.message = message
        self.number = number
    }
}

/// The preparation's registration and grant remain current until the final
/// check immediately before JavaScript begins.
public struct AppScriptPreparation {
    private let validate: () throws -> Void
    private let finish: () -> Void

    init(validate: @escaping () throws -> Void = {}, finish: @escaping () -> Void = {}) {
        self.validate = validate
        self.finish = finish
    }

    public func check() throws { try validate() }
    public func end() { finish() }
}
