import Foundation

public enum CommandExecution: String, Codable, Equatable, Hashable, Sendable {
    case host
    case javascript
}

public enum HostCommand: String, CaseIterable, Sendable {
    case openURL = "url.open"
    case openApplication = "application.open"
    case openFile = "file.open"
    case openFolder = "folder.open"
    case invokeKeyboardShortcut = "keyboard_shortcut.invoke"
    case invokeService = "service.invoke"
    case invokeShortcut = "shortcut.invoke"
    case copyText = "clipboard.copy"
    case pasteText = "clipboard.paste"
    case cutText = "clipboard.cut"
    case captureArea = "screen.capture_area"
    case captureFullScreen = "screen.capture_full_screen"
    case captureWindow = "screen.capture_window"
    public var captureSource: ScreenCaptureSource? {
        switch self {
        case .captureArea: return .area
        case .captureFullScreen: return .fullScreen
        case .captureWindow: return .window
        default: return nil
        }
    }

    public func resolvedURL(from input: JSONValue) -> URL? {
        guard self == .openURL,
              let value = stringValue(from: input, keys: valueKeys),
              let url = URL(string: value),
              url.scheme?.isEmpty == false else { return nil }
        return url
    }

    public func isValidInput(_ input: JSONValue) -> Bool {
        switch self {
        case .openURL:
            if case .object(let fields) = input, fields["application"] != nil { return (try? OpenURLInput(input)) != nil }
            return resolvedURL(from: input) != nil
        case .openApplication:
            return stringValue(from: input, keys: valueKeys) != nil
        case .openFile, .openFolder:
            if case .object(let fields) = input, fields["application"] != nil { return (try? OpenPathInput(input)) != nil }
            return stringValue(from: input, keys: valueKeys) != nil
        case .invokeKeyboardShortcut:
            return (try? CommandKeyboardShortcutInput(input)) != nil
        case .invokeService:
            return validNamedInput(input, keys: valueKeys)
        case .invokeShortcut:
            return validNamedInput(input, keys: valueKeys)
        case .copyText:
            return input == .null || containsStringValue(from: input, keys: valueKeys)
        case .pasteText, .cutText, .captureArea, .captureFullScreen, .captureWindow:
            return input == .null
        }
    }

    private func validNamedInput(_ input: JSONValue, keys: [String]) -> Bool {
        switch input {
        case .string:
            return stringValue(from: input, keys: keys) != nil
        case .object(let values):
            guard stringValue(from: input, keys: keys) != nil else { return false }
            guard let payload = values["input"] else { return true }
            if case .string = payload { return true }
            return false
        default:
            return false
        }
    }

    private func stringValue(from input: JSONValue, keys: [String]) -> String? {
        switch input {
        case .string(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : value
        case .object(let values):
            for key in keys {
                if case .string(let value) = values[key],
                   !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return value
                }
            }
            return nil
        default:
            return nil
        }
    }

    private func containsStringValue(from input: JSONValue, keys: [String]) -> Bool {
        switch input {
        case .string:
            return true
        case .object(let values):
            return keys.contains { key in
                if case .string = values[key] { return true }
                return false
            }
        default:
            return false
        }
    }
}

public struct CommandDeclaration: Codable, Equatable, Hashable, Sendable {
    public let id: CommandID
    public let title: String
    public let execution: CommandExecution
    public let isConfigurable: Bool
    public let script: String?
    public let configurationField: CommandConfigurationField?
    public let explanation: String?
    public let configurationFields: [CommandConfigurationField]
    public let deepLinkTemplate: String?
    public let hostServiceID: String?
    public let fixedInput: JSONValue?
    public let icon: IconDeclaration?

    public init(
        id: CommandID,
        title: String,
        execution: CommandExecution = .host,
        isConfigurable: Bool = true,
        script: String? = nil,
        configurationField: CommandConfigurationField? = nil,
        explanation: String? = nil,
        configurationFields: [CommandConfigurationField] = [],
        deepLinkTemplate: String? = nil,
        hostServiceID: String? = nil,
        fixedInput: JSONValue? = nil,
        icon: IconDeclaration? = nil
    ) {
        self.id = id
        self.title = title
        self.execution = execution
        self.isConfigurable = isConfigurable
        self.script = script
        self.configurationField = configurationField
        self.explanation = explanation
        self.configurationFields = configurationFields
        self.deepLinkTemplate = deepLinkTemplate
        self.hostServiceID = hostServiceID
        self.fixedInput = hostServiceID == nil ? nil : fixedInput
        self.icon = icon
    }

    public var scriptPath: String? { script }

    public init(
        id: CommandID,
        title: String,
        execution: CommandExecution = .javascript,
        isConfigurable: Bool = true,
        scriptPath: String
    ) {
        self.init(
            id: id,
            title: title,
            execution: execution,
            isConfigurable: isConfigurable,
            script: scriptPath
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case execution
        case isConfigurable = "is_configurable"
        case hostServiceID = "host_command"
        case script
        case configurationField = "configuration_field"
        case explanation = "description"
        case configurationFields = "configuration_fields"
        case deepLinkTemplate = "deep_link_template"
        case fixedInput = "input"
        case icon
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hostServiceID = try container.decodeIfPresent(String.self, forKey: .hostServiceID)
        let id = try container.decode(CommandID.self, forKey: .id)
        let icon = try container.contains(.icon)
            ? IconDeclaration(parsing: container.decode(JSONValue.self, forKey: .icon), "Command \(id.rawValue)'s icon")
            : nil
        self.init(
            id: id,
            title: try container.decode(String.self, forKey: .title),
            execution: try container.decode(CommandExecution.self, forKey: .execution),
            isConfigurable: try container.decodeIfPresent(Bool.self, forKey: .isConfigurable) ?? true,
            script: try container.decodeIfPresent(String.self, forKey: .script),
            configurationField: try container.decodeIfPresent(CommandConfigurationField.self, forKey: .configurationField),
            explanation: try container.decodeIfPresent(String.self, forKey: .explanation),
            configurationFields: try container.decodeIfPresent(
                [CommandConfigurationField].self,
                forKey: .configurationFields
            ) ?? [],
            deepLinkTemplate: try container.decodeIfPresent(String.self, forKey: .deepLinkTemplate),
            hostServiceID: hostServiceID,
            fixedInput: hostServiceID == nil ? nil : try container.decodeIfPresent(JSONValue.self, forKey: .fixedInput),
            icon: icon
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(execution, forKey: .execution)
        try container.encode(isConfigurable, forKey: .isConfigurable)
        try container.encodeIfPresent(hostServiceID, forKey: .hostServiceID)
        try container.encodeIfPresent(fixedInput, forKey: .fixedInput)
        try container.encodeIfPresent(script, forKey: .script)
        try container.encodeIfPresent(configurationField, forKey: .configurationField)
        try container.encodeIfPresent(explanation, forKey: .explanation)
        if !configurationFields.isEmpty {
            try container.encode(configurationFields, forKey: .configurationFields)
        }
        try container.encodeIfPresent(deepLinkTemplate, forKey: .deepLinkTemplate)
        try container.encodeIfPresent(icon, forKey: .icon)
    }

    /// Display text and configuration metadata may change without invalidating
    /// an existing Action. Its executable definition still needs to match.
    public func matchesExecutableDefinition(_ other: CommandDeclaration) -> Bool {
        id == other.id
            && execution == other.execution
            && hostServiceID == other.hostServiceID
            && script == other.script
            && deepLinkTemplate == other.deepLinkTemplate
    }
}

public struct PluginManifest: Codable, Equatable, Sendable {
    public static let supportedProtocolVersion = "1.0"
    public static var compatibilityMigrationMessage: String {
        "Update this Plugin to declare engines.spinnet (for example \(HostCompatibility.current.rawValue)) "
            + "and remove api_level and candidate_contracts. Old interface declarations are no longer supported."
    }

    public let protocolVersion: String
    public let hostCompatibility: HostCompatibility
    public let appScripts: [AppScriptDeclaration]
    public let externalAppConnections: [ExternalAppConnectionDeclaration]
    public let id: PluginID
    public let name: String
    public let explanation: String?
    public let version: String
    public let icon: IconDeclaration?
    public let tags: [String]
    public let capabilities: [PluginCapability]
    public let capabilityPurposes: [PluginCapability: String]
    public let capabilityScopes: [PluginCapabilityScope]
    public let commands: [CommandDeclaration]

    public func command(_ id: CommandID) -> CommandDeclaration? {
        commands.first { $0.id == id }
    }

    public func title(of action: ActionConfiguration) -> String {
        guard id == action.pluginID else { return action.title }
        return command(action.commandID)?.title ?? action.title
    }

    public let preset: MenuItemPresetDeclaration
    public let settingsFields: [CommandConfigurationField]
    public let defaultSettings: [String: JSONValue]
    public let migrations: PluginMigrations
    public let updateSource: PluginUpdateSource?

    public init(
        protocolVersion: String = Self.supportedProtocolVersion,
        hostCompatibility: HostCompatibility = .current,
        appScripts: [AppScriptDeclaration] = [],
        externalAppConnections: [ExternalAppConnectionDeclaration] = [],
        id: PluginID,
        name: String,
        explanation: String? = nil,
        version: String,
        icon: IconDeclaration? = nil,
        tags: [String] = [],
        capabilities: [PluginCapability] = [],
        capabilityPurposes: [PluginCapability: String] = [:],
        capabilityScopes: [PluginCapabilityScope] = [],
        commands: [CommandDeclaration],
        preset: MenuItemPresetDeclaration = MenuItemPresetDeclaration(),
        settingsFields: [CommandConfigurationField] = [],
        defaultSettings: [String: JSONValue] = [:],
        migrations: PluginMigrations = PluginMigrations(),
        updateSource: PluginUpdateSource? = nil
    ) throws {
        self.protocolVersion = protocolVersion
        self.hostCompatibility = hostCompatibility
        self.appScripts = appScripts
        self.externalAppConnections = externalAppConnections
        self.id = id
        self.name = name
        self.explanation = explanation
        self.version = version
        self.icon = icon
        self.tags = tags
        self.capabilities = capabilities
        self.capabilityPurposes = capabilityPurposes
        self.capabilityScopes = capabilityScopes
        self.commands = commands
        self.preset = preset
        self.settingsFields = settingsFields
        self.defaultSettings = defaultSettings
        self.migrations = migrations
        self.updateSource = updateSource
        try validate()
    }

    private enum CodingKeys: String, CodingKey {
        case protocolVersion = "protocol_version"
        case engines
        case obsoleteAPILevel = "api_level"
        case obsoleteCandidates = "candidate_contracts"
        case appScripts = "app_scripts"
        case externalAppConnections = "external_app_connections"
        case id
        case name
        case explanation = "description"
        case version
        case icon
        case tags
        case capabilities
        case capabilityPurposes = "capability_purposes"
        case capabilityScopes = "capability_scopes"
        case commands
        case preset
        case settingsFields = "settings_fields"
        case defaultSettings = "default_settings"
        case migrations
        case updateSource = "update_source"
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(protocolVersion, forKey: .protocolVersion)
        try container.encode(["spinnet": hostCompatibility], forKey: .engines)
        if !appScripts.isEmpty { try container.encode(appScripts, forKey: .appScripts) }
        if !externalAppConnections.isEmpty { try container.encode(externalAppConnections, forKey: .externalAppConnections) }
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(explanation, forKey: .explanation)
        try container.encode(version, forKey: .version)
        try container.encodeIfPresent(icon, forKey: .icon)
        if !tags.isEmpty { try container.encode(tags, forKey: .tags) }
        try container.encode(capabilities, forKey: .capabilities)
        if !capabilityPurposes.isEmpty {
            try container.encode(Dictionary(uniqueKeysWithValues: capabilityPurposes.map { ($0.key.rawValue, $0.value) }),
                                 forKey: .capabilityPurposes)
        }
        try container.encode(capabilityScopes, forKey: .capabilityScopes)
        try container.encode(commands, forKey: .commands)
        try container.encode(preset, forKey: .preset)
        if !settingsFields.isEmpty { try container.encode(settingsFields, forKey: .settingsFields) }
        if !defaultSettings.isEmpty { try container.encode(defaultSettings, forKey: .defaultSettings) }
        if !migrations.isEmpty { try container.encode(migrations, forKey: .migrations) }
        try container.encodeIfPresent(updateSource, forKey: .updateSource)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard !container.contains(.obsoleteAPILevel), !container.contains(.obsoleteCandidates),
              container.contains(.engines) else {
            throw ConfigurationError.invalidManifest(Self.compatibilityMigrationMessage)
        }
        let engines = try container.decode([String: HostCompatibility].self, forKey: .engines)
        guard engines.count == 1, let compatibility = engines["spinnet"] else {
            throw ConfigurationError.invalidManifest("engines must declare only spinnet with a supported Host version range")
        }
        self.hostCompatibility = compatibility
        self.protocolVersion = try container.decode(String.self, forKey: .protocolVersion)
        self.appScripts = container.contains(.appScripts) ? try container.decode([AppScriptDeclaration].self, forKey: .appScripts) : []
        self.externalAppConnections = try container.decodeIfPresent([ExternalAppConnectionDeclaration].self, forKey: .externalAppConnections) ?? []
        if container.contains(.externalAppConnections), externalAppConnections.isEmpty {
            throw ConfigurationError.invalidManifest("external_app_connections names no External App")
        }
        self.id = try container.decode(PluginID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.explanation = try container.decodeIfPresent(String.self, forKey: .explanation)
        self.version = try container.decode(String.self, forKey: .version)
        // Present means declared: an explicit null is refused, not ignored.
        self.icon = try container.contains(.icon)
            ? IconDeclaration(parsing: container.decode(JSONValue.self, forKey: .icon), "icon")
            : nil
        self.tags = try container.contains(.tags)
            ? PluginTag.parsing(container.decode(JSONValue.self, forKey: .tags))
            : []
        self.capabilities = try container.decodeIfPresent(
            [PluginCapability].self,
            forKey: .capabilities
        ) ?? []
        self.capabilityPurposes = try container.contains(.capabilityPurposes)
            ? Self.purposes(container.decode([String: String].self, forKey: .capabilityPurposes)) : [:]
        self.capabilityScopes = try container.decodeIfPresent([PluginCapabilityScope].self, forKey: .capabilityScopes) ?? []
        self.commands = try container.decode([CommandDeclaration].self, forKey: .commands)
        self.preset = try container.decodeIfPresent(
            MenuItemPresetDeclaration.self,
            forKey: .preset
        ) ?? MenuItemPresetDeclaration()
        self.settingsFields = try container.decodeIfPresent([CommandConfigurationField].self, forKey: .settingsFields) ?? []
        self.defaultSettings = try container.decodeIfPresent([String: JSONValue].self, forKey: .defaultSettings) ?? [:]
        self.migrations = try container.decodeIfPresent(PluginMigrations.self, forKey: .migrations) ?? PluginMigrations()
        self.updateSource = try container.decodeIfPresent(PluginUpdateSource.self, forKey: .updateSource)
        try validate()
    }

    private static func purposes(_ declared: [String: String]) throws -> [PluginCapability: String] {
        try declared.reduce(into: [:]) { purposes, entry in
            guard let capability = PluginCapability(rawValue: entry.key) else {
                throw ConfigurationError.invalidManifest("capability_purposes names \(entry.key), which is not a Capability")
            }
            purposes[capability] = entry.value
        }
    }

    public static let longestPurpose = 120

    public var vocabularyTags: [PluginTag] { tags.compactMap(PluginTag.init(rawValue:)) }

    public func validate() throws {
        guard protocolVersion == Self.supportedProtocolVersion else {
            throw ConfigurationError.invalidManifest(
                "Unsupported protocol version \(protocolVersion)"
            )
        }
        try validateText(id.rawValue, name: "Plugin ID")
        try validateText(name, name: "Plugin name")
        if let explanation { try validateText(explanation, name: "Plugin description") }
        try validateText(version, name: "Plugin version")
        _ = try PluginTag.parsing(.array(tags.map(JSONValue.string)))
        if updateSource != nil {
            guard PluginUpdateSource.isTagSafe(id) else {
                throw ConfigurationError.invalidManifest(
                    "A Plugin with an Update Source needs an ID of ASCII letters, digits, '.', '_' and '-' that can name a release tag")
            }
            _ = try PluginVersion(version)
        }
        guard Set(capabilities).count == capabilities.count else {
            throw ConfigurationError.invalidManifest("Plugin declares a Capability more than once")
        }
        for (capability, purpose) in capabilityPurposes {
            guard capabilities.contains(capability) else {
                throw ConfigurationError.invalidManifest(
                    "capability_purposes names \(capability.rawValue), which the Plugin does not declare")
            }
            guard !purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  purpose.unicodeScalars.count <= Self.longestPurpose,
                  !purpose.unicodeScalars.contains(where: CharacterSet.newlines.contains) else {
                throw ConfigurationError.invalidManifest(
                    "The purpose of \(capability.rawValue) must be one line of at most \(Self.longestPurpose) characters")
            }
        }
        guard !commands.isEmpty else {
            throw ConfigurationError.invalidManifest("Plugin declares no Commands")
        }
        guard Set(capabilityScopes.map(\.capability)).count == capabilityScopes.count else {
            throw ConfigurationError.invalidManifest("Duplicate Capability scope")
        }
        for scope in capabilityScopes {
            try validateExternalApps(in: scope)
            guard capabilities.contains(scope.capability), !scope.commandIDs.isEmpty,
                  Set(scope.commandIDs).count == scope.commandIDs.count,
                  scope.commandIDs.allSatisfy({ id in commands.contains { $0.id == id } }),
                  scope.httpsHosts.allSatisfy({ host in
                      guard let url = URL(string: "https://" + host) else { return false }
                      return !host.contains("*") && url.host == host && url.path.isEmpty && url.port == nil
                          && url.user == nil && url.query == nil && url.fragment == nil
                  }) else {
                throw ConfigurationError.invalidManifest("Invalid Capability scope")
            }
            if [.readReviewedTools, .runReviewedToolTasks].contains(scope.capability) {
                guard !scope.reviewedTools.isEmpty, Set(scope.reviewedTools.map(\.tool)).count == scope.reviewedTools.count,
                      scope.dataTypes.isEmpty, !scope.includesExistingHostData, scope.httpsHosts.isEmpty, scope.externalApps.isEmpty,
                      scope.reviewedTools.allSatisfy({ tool in
                          tool.tool == "homebrew" && !tool.operations.isEmpty && !tool.kinds.isEmpty
                          && Set(tool.operations).count == tool.operations.count && Set(tool.kinds).count == tool.kinds.count
                          && tool.operations.allSatisfy { (scope.capability == .readReviewedTools ? HomebrewReadInput.operations : HomebrewTaskInput.operations).contains($0) }
                          && tool.kinds.allSatisfy { ["formula", "cask"].contains($0) }
                      }) else { throw ConfigurationError.invalidManifest("Invalid reviewed tool read scope") }
            } else if !scope.reviewedTools.isEmpty {
                throw ConfigurationError.invalidManifest("Only reviewed tool Capabilities declare reviewed_tools")
            }
            if (scope.capability == .contactHTTPS && scope.httpsHosts.isEmpty)
                || ([PluginCapability.controlExternalApp, .openAppLinks].contains(scope.capability) && scope.externalApps.isEmpty)
                || ([PluginCapability.readCurrentClipboard, .readClipboardHistory].contains(scope.capability) && scope.dataTypes.isEmpty)
                || (scope.capability == .readClipboardHistory && !scope.includesExistingHostData) {
                throw ConfigurationError.invalidManifest("Capability scope must name all affected data and targets")
            }
            if [.readSelectedText, .writeClipboard].contains(scope.capability) &&
                (!scope.httpsHosts.isEmpty || !scope.externalApps.isEmpty || scope.includesExistingHostData ||
                 scope.dataTypes.contains(where: { $0 != "text" })) {
                throw ConfigurationError.invalidManifest("This Capability only supports current text data")
            }
            if [.positionFocusedWindow, .pinFocusedWindow].contains(scope.capability) &&
                (!scope.httpsHosts.isEmpty || !scope.externalApps.isEmpty || scope.includesExistingHostData ||
                 !scope.dataTypes.isEmpty) {
                throw ConfigurationError.invalidManifest("This Capability acts only on the focused window")
            }
            if scope.capability == .navigateFilePanels &&
                (!scope.httpsHosts.isEmpty || !scope.externalApps.isEmpty || scope.includesExistingHostData ||
                 !scope.dataTypes.isEmpty) {
                throw ConfigurationError.invalidManifest("This Capability only takes the Open or Save panel in front to a folder")
            }
            if [.openURL, .openLocalPath].contains(scope.capability) &&
                (!scope.httpsHosts.isEmpty || !scope.externalApps.isEmpty || scope.includesExistingHostData ||
                 !scope.dataTypes.isEmpty) {
                throw ConfigurationError.invalidManifest("This Capability opens a target without returning its contents")
            }
            if CurrentAppAddition.capabilities.contains(scope.capability) &&
                (!scope.httpsHosts.isEmpty || !scope.externalApps.isEmpty || scope.includesExistingHostData ||
                 !scope.dataTypes.isEmpty) {
                throw ConfigurationError.invalidManifest("This Capability acts only on the App in front, which Spinnet names")
            }
            if scope.capability == .captureScreen &&
                (!scope.httpsHosts.isEmpty || !scope.externalApps.isEmpty || scope.includesExistingHostData ||
                 !scope.dataTypes.isEmpty) {
                throw ConfigurationError.invalidManifest("This Capability only starts a Host-run screen capture")
            }
            if scope.capability == .insertIntoFocusedApp &&
                (!scope.httpsHosts.isEmpty || !scope.externalApps.isEmpty || scope.includesExistingHostData ||
                 scope.dataTypes.contains(where: { $0 != "text" })) {
                throw ConfigurationError.invalidManifest("This Capability only inserts text into the focused App")
            }
        }
        for capability in capabilities where ![.readSelectedText, .writeClipboard, .positionFocusedWindow, .pinFocusedWindow, .openURL, .openLocalPath, .captureScreen, .readFrontmostApp, .quitFrontmostApp, .keepAwake, .readSystemStatus, .navigateFilePanels].contains(capability) {
            guard scope(for: capability) != nil else {
                throw ConfigurationError.invalidManifest("\(capability.title) requires a concrete Capability scope")
            }
        }

        var commandIDs = Set<CommandID>()
        for command in commands {
            guard commandIDs.insert(command.id).inserted else {
                throw ConfigurationError.invalidManifest(
                    "Duplicate Command ID \(command.id.rawValue)"
                )
            }
            try validateText(command.id.rawValue, name: "Command ID")
            try validateText(command.title, name: "Command title")
            if let explanation = command.explanation {
                try validateText(explanation, name: "Command description")
            }
            try validate(command)
            try validateConfigurationField(command)
        }
        try AppScriptDeclaration.validate(self)
        try ExternalAppConnections.validate(self)
        try validateSettings()
        try migrations.validate(commands: commands, settingsKeys: Set(settingsFields.compactMap(\.key)))

        let primaryCommandID = preset.defaultPrimaryCommandID ?? commands[0].id
        guard commandIDs.contains(primaryCommandID) else {
            throw ConfigurationError.invalidManifest("Preset Primary Command is not declared")
        }
        guard Set(preset.defaultAlternateCommandIDs).count == preset.defaultAlternateCommandIDs.count,
              !preset.defaultAlternateCommandIDs.contains(primaryCommandID),
              preset.defaultAlternateCommandIDs.allSatisfy(commandIDs.contains) else {
            throw ConfigurationError.invalidManifest("Preset Alternate Commands are invalid")
        }
        guard preset.defaultInputs.keys.allSatisfy({ commandID in
            guard let command = commands.first(where: { $0.id == commandID }) else {
                return false
            }
            return command.isConfigurable
        }) else {
            throw ConfigurationError.invalidManifest(
                "Preset input references an undeclared or non-configurable Command"
            )
        }
        if preset.readiness == .readyToUse {
            let defaultCommandIDs = [primaryCommandID] + preset.defaultAlternateCommandIDs
            for commandID in defaultCommandIDs {
                guard let command = commands.first(where: { $0.id == commandID }) else {
                    throw ConfigurationError.invalidManifest(
                        "Ready-to-Use Preset references an undeclared Command"
                    )
                }
                guard command.isConfigurable else { continue }
                guard let input = preset.defaultInputs[commandID],
                      validDefaultInput(input, for: command) else {
                    throw ConfigurationError.invalidManifest(
                        "Ready-to-Use Preset input is invalid for Command \(commandID.rawValue)"
                    )
                }
            }
        }
    }

    private func validate(_ command: CommandDeclaration) throws {
        let opensDeepLink = command.hostServiceID == HostServiceCatalogue.deepLinkOperation
        guard opensDeepLink == (command.deepLinkTemplate != nil) else {
            throw ConfigurationError.invalidManifest(
                "Command \(command.id.rawValue) names a deep_link_template exactly when it runs \(HostServiceCatalogue.deepLinkOperation)"
            )
        }
        switch command.execution {
        case .host:
            guard command.hostServiceID != nil, command.script == nil else {
                throw ConfigurationError.invalidManifest(
                    "Host Command \(command.id.rawValue) must declare host_command only"
                )
            }
            if opensDeepLink { try validateDeepLinkCommand(command) }
        case .javascript:
            guard let script = command.script,
                  isValidScriptReference(script),
                  command.hostServiceID == nil else {
                throw ConfigurationError.invalidManifest(
                    "JavaScript Command \(command.id.rawValue) must declare a relative script only"
                )
            }
        }
    }

    private func validateExternalApps(in scope: PluginCapabilityScope) throws {
        guard !scope.externalApps.isEmpty else { return }
        guard [.controlExternalApp, .openAppLinks].contains(scope.capability) else {
            throw ConfigurationError.invalidManifest("Only control_external_app and open_app_links can declare External Apps")
        }
        guard Set(scope.externalApps.map(\.bundleID)).count == scope.externalApps.count else {
            throw ConfigurationError.invalidManifest("Duplicate External App")
        }
        var ids = Set<String>()
        for app in scope.externalApps {
            guard AppScriptDeclaration.validBundleID(app.bundleID) else {
                throw ConfigurationError.invalidManifest("\(app.bundleID) is not a bundle ID")
            }
            guard !RefusedApps.contains(app.bundleID) else {
                throw ConfigurationError.invalidManifest(
                    "No Plugin may control or link into \(app.displayName), which runs whatever it is told to")
            }
            try validateText(app.name ?? "", name: "External App name")
            if scope.capability == .controlExternalApp {
                guard app.deepLinkTemplates.isEmpty else { throw DeepLinkTemplate.retiredScopeRefusal }
                guard app.scripting else {
                    throw ConfigurationError.invalidManifest("\(app.displayName) needs scripting in a control_external_app scope")
                }
            } else {
                guard !app.scripting, !app.deepLinkTemplates.isEmpty else {
                    throw ConfigurationError.invalidManifest(
                        "\(app.displayName) needs deep_link_templates, and no scripting, in an open_app_links scope")
                }
            }
            for template in app.deepLinkTemplates {
                try template.validate()
                guard ids.insert(template.id).inserted else {
                    throw ConfigurationError.invalidManifest("Deep Link Template \(template.id) is declared twice")
                }
            }
        }
    }

    private func validateDeepLinkCommand(_ command: CommandDeclaration) throws {
        guard let id = command.deepLinkTemplate,
              let scope = scope(for: .openAppLinks), scope.commandIDs.contains(command.id),
              let template = scope.externalApps.flatMap(\.deepLinkTemplates).first(where: { $0.id == id }) else {
            throw ConfigurationError.invalidManifest(
                "Command \(command.id.rawValue) must name a Deep Link Template its open_app_links scope declares for it"
            )
        }
        for parameter in template.parameters {
            let field = command.configurationFields.first { $0.key == parameter.key }
            let fits: Bool
            switch parameter.kind {
            case .choice: fits = field?.kind == .choice && Set(field?.choices ?? []).isSubset(of: parameter.choices)
            case .text: fits = field?.kind == .text || field?.kind == .multilineText
            }
            guard fits else {
                throw ConfigurationError.invalidManifest(
                    "Command \(command.id.rawValue) must fill \(parameter.key) from a configuration field that offers only its values"
                )
            }
        }
    }

    private func validateConfigurationField(_ command: CommandDeclaration) throws {
        if !command.configurationFields.isEmpty {
            guard command.isConfigurable, command.configurationField == nil else {
                throw ConfigurationError.invalidManifest(
                    "Command \(command.id.rawValue) must be configurable and declare either configuration_field or configuration_fields"
                )
            }
            var keys = Set<String>()
            for field in command.configurationFields {
                guard !CommandDeclaration.settingsOnlyKinds.contains(field.kind) else {
                    throw ConfigurationError.invalidManifest(
                        "A \(field.kind.rawValue) field is only valid in settings_fields"
                    )
                }
                guard let key = field.key, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      key.count <= 64, keys.insert(key).inserted,
                      CommandDeclaration.fieldSetKinds.contains(field.kind) else {
                    throw ConfigurationError.invalidManifest(
                        "Configuration fields of Command \(command.id.rawValue) need unique keys and single-value kinds"
                    )
                }
                try validateFieldMetadata(field)
            }
            for field in command.configurationFields {
                guard let condition = field.usedWhen else { continue }
                guard condition.key != field.key, !condition.values.isEmpty,
                      let governing = command.configurationFields.first(where: { $0.key == condition.key }),
                      governing.kind == .choice,
                      Set(condition.values).isSubset(of: governing.choices) else {
                    throw ConfigurationError.invalidManifest(
                        "used_when in Command \(command.id.rawValue) must name another choice field and some of its choices"
                    )
                }
            }
        }
        for field in command.configurationFields where field.group != nil {
            throw ConfigurationError.invalidManifest("group is only valid inside settings_fields")
        }
        guard let field = command.configurationField else { return }
        guard field.group == nil else {
            throw ConfigurationError.invalidManifest("group is only valid inside settings_fields")
        }
        guard !CommandDeclaration.settingsOnlyKinds.contains(field.kind) else {
            throw ConfigurationError.invalidManifest(
                "A \(field.kind.rawValue) field is only valid in settings_fields"
            )
        }
        guard field.kind != .orderedChoices else {
            throw ConfigurationError.invalidManifest("An ordered_choices field is only valid in settings_fields")
        }
        guard field.usedWhen == nil else {
            throw ConfigurationError.invalidManifest("used_when is only valid inside configuration_fields")
        }
        guard command.isConfigurable else {
            throw ConfigurationError.invalidManifest(
                "Non-configurable Command \(command.id.rawValue) cannot declare a Configuration field"
            )
        }
        guard !CommandDeclaration.fieldSetOnlyKinds.contains(field.kind) else {
            throw ConfigurationError.invalidManifest(
                "A \(field.kind.rawValue) field must be declared in configuration_fields"
            )
        }
        try validateFieldMetadata(field)
    }

    private func validateSettings() throws {
        var keys = Set<String>()
        for field in settingsFields {
            guard let key = field.key, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  key.count <= 64, keys.insert(key).inserted,
                  CommandDeclaration.fieldSetKinds.contains(field.kind) || field.kind == .orderedChoices
                    || CommandDeclaration.settingsOnlyKinds.contains(field.kind) else {
                throw ConfigurationError.invalidManifest(
                    "Settings fields need unique keys and single-value, ordered_choices or list kinds"
                )
            }
            guard !(field.kind == .orderedChoices && field.overridable) else {
                throw ConfigurationError.invalidManifest("An ordered_choices setting cannot be overridable")
            }
            guard !(field.kind == .list && field.overridable) else {
                throw ConfigurationError.invalidManifest("A list setting cannot be overridable")
            }
            try validateFieldMetadata(field)
        }
        for field in settingsFields {
            guard let condition = field.usedWhen else { continue }
            guard condition.key != field.key, !condition.values.isEmpty,
                  let governing = settingsFields.first(where: { $0.key == condition.key }),
                  governing.kind == .choice || governing.kind == .orderedChoices,
                  Set(condition.values).isSubset(of: governing.choices) else {
                throw ConfigurationError.invalidManifest(
                    "used_when in settings_fields must name another choice or ordered_choices setting and some of its choices"
                )
            }
        }
        for command in commands {
            if command.configurationFields.contains(where: \.overridable) || command.configurationField?.overridable == true {
                throw ConfigurationError.invalidManifest("overridable is only valid inside settings_fields")
            }
            if command.configurationFields.contains(where: { $0.key.map(keys.contains) ?? false }) {
                throw ConfigurationError.invalidManifest(
                    "Command \(command.id.rawValue) declares a field that is also a Plugin setting"
                )
            }
        }
        for (key, value) in defaultSettings {
            guard let field = settingsFields.first(where: { $0.key == key }), field.acceptsMemberValue(value) else {
                throw ConfigurationError.invalidManifest("default_settings names an unknown setting or an invalid value for \(key)")
            }
        }
    }

    private func validateFieldMetadata(_ field: CommandConfigurationField) throws {
        if let title = field.title {
            try validateText(title, name: "Configuration field title")
        }
        if let placeholder = field.placeholder {
            guard placeholder.count <= 512 else {
                throw ConfigurationError.invalidManifest(
                    "Configuration field placeholder is too long"
                )
            }
        }
        let offersChoices = field.kind == .choice || field.kind == .orderedChoices
        guard offersChoices || field.choices.isEmpty else {
            throw ConfigurationError.invalidManifest(
                "Configuration field choices require the choice or ordered_choices kind"
            )
        }
        guard field.choiceTitles.isEmpty || field.choiceTitles.count == field.choices.count else {
            throw ConfigurationError.invalidManifest(
                "Configuration field choice_titles must name every choice"
            )
        }
        if offersChoices {
            guard !field.choices.isEmpty,
                  Set(field.choices).count == field.choices.count,
                  field.choices.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw ConfigurationError.invalidManifest(
                    "Choice Configuration field must declare unique non-empty choices"
                )
            }
        }
        try validateListColumns(field)
    }

    private func validateListColumns(_ field: CommandConfigurationField) throws {
        guard field.kind == .list else {
            guard field.columns.isEmpty, field.maxRows == nil else {
                throw ConfigurationError.invalidManifest("columns and max_rows are only valid on a list field")
            }
            return
        }
        guard (1...CommandConfigurationField.listColumnLimit).contains(field.columns.count) else {
            throw ConfigurationError.invalidManifest(
                "A list field needs one to \(CommandConfigurationField.listColumnLimit) columns"
            )
        }
        var keys = Set<String>()
        for column in field.columns {
            guard !column.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, column.key.count <= 64,
                  keys.insert(column.key).inserted else {
                throw ConfigurationError.invalidManifest("List columns need unique keys")
            }
            if let title = column.title {
                try validateText(title, name: "List column title")
            }
            guard (column.placeholder?.count ?? 0) <= 512 else {
                throw ConfigurationError.invalidManifest("List column placeholder is too long")
            }
            if let maxLength = column.maxLength {
                guard column.kind == .text, (1...ListFieldColumn.textLengthLimit).contains(maxLength) else {
                    throw ConfigurationError.invalidManifest(
                        "max_length is only valid on a text column, from 1 to \(ListFieldColumn.textLengthLimit)"
                    )
                }
            }
        }
        if let maxRows = field.maxRows {
            guard (1...CommandConfigurationField.listRowLimit).contains(maxRows) else {
                throw ConfigurationError.invalidManifest(
                    "max_rows must be from 1 to \(CommandConfigurationField.listRowLimit)"
                )
            }
        }
    }

    private func validDefaultInput(_ input: JSONValue, for command: CommandDeclaration) -> Bool {
        CommandInputValidation.problem(with: input, for: command, in: self) == nil
    }

    private func isValidScriptReference(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 256,
              !trimmed.hasPrefix("/"), !trimmed.contains("\\") else { return false }
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        return !components.contains(".") && !components.contains("..")
    }

    private func validateText(_ value: String, name: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.invalidManifest("\(name) is empty")
        }
        guard value.count <= 256 else {
            throw ConfigurationError.invalidManifest("\(name) is too long")
        }
    }
}

public struct PluginPackage {
    public let rootURL: URL
    public let appScriptSources: [String: String]
    public let manifest: PluginManifest
    public let language: String
    public let strings: [String: String]
    /// Compatibility packages can remain registered for persisted Actions
    /// without adding another user-facing Library entry.
    public let isVisibleInLibrary: Bool

    public init(
        rootURL: URL,
        manifest: PluginManifest,
        isVisibleInLibrary: Bool = true,
        language: String = "en",
        strings: [String: String] = [:],
        appScriptSources: [String: String] = [:]
    ) {
        self.rootURL = rootURL
        self.appScriptSources = appScriptSources
        self.manifest = manifest
        self.isVisibleInLibrary = isVisibleInLibrary
        self.language = language
        self.strings = strings
    }
}

public enum PluginManifestLoader {
    public static func decode(_ data: Data) throws -> PluginManifest {
        do {
            return try JSONDecoder().decode(PluginManifest.self, from: data)
        } catch let error as ConfigurationError {
            throw error
        } catch {
            throw ConfigurationError.invalidManifest(error.localizedDescription)
        }
    }

    public static func load(packageAt rootURL: URL, languages: [String] = PluginLanguage.preferences) throws -> PluginPackage {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw ConfigurationError.invalidManifest("Plugin package is not a directory")
        }
        let manifestURL = rootURL.appendingPathComponent("manifest.json")
        let manifest = try decode(Data(contentsOf: manifestURL))
        try manifest.checkIconPictures(in: rootURL)
        let tables = try PluginLocalization.load(in: rootURL, manifest: manifest)
        let language = PluginLanguage.best(among: Array(tables.keys), for: languages)
        let strings = tables[language] ?? [:]
        return PluginPackage(rootURL: rootURL, manifest: try manifest.localized(by: strings),
                             language: language, strings: strings,
                             appScriptSources: try AppScriptDeclaration.readSources(manifest.appScripts, in: rootURL))
    }
}

public struct ActionConfiguration: Codable, Equatable, Hashable {
    public let id: ActionID
    public let pluginID: PluginID
    public let commandID: CommandID
    public let title: String
    public let execution: CommandExecution
    public let isConfigurable: Bool
    public let script: String?
    public let deepLinkTemplate: String?
    /// Nil for a script, and for an Action stored by an earlier Spinnet that
    /// named its operation differently: that one keeps its place in the Menu,
    /// asks for repair and never runs.
    public let hostServiceID: String?
    public let input: JSONValue

    public init(
        id: ActionID,
        pluginID: PluginID,
        command: CommandDeclaration,
        input: JSONValue
    ) throws {
        if command.execution == .host, command.hostServiceID == nil {
            throw ConfigurationError.invalidAction("Host Action is missing its Host Command")
        }
        try self.init(storedID: id, pluginID: pluginID, command: command, input: input)
    }

    /// An Action as stored. One that names no operation still loads, so it
    /// cannot take the rest of the configuration down with it.
    private init(storedID id: ActionID, pluginID: PluginID, command: CommandDeclaration, input: JSONValue) throws {
        guard !id.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.invalidAction("Action ID is empty")
        }
        guard !pluginID.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.invalidAction("Plugin ID is empty")
        }
        guard !command.id.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.invalidAction("Command ID is empty")
        }
        guard !command.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.invalidAction("Action title is empty")
        }
        switch command.execution {
        case .host:
            guard command.script == nil else {
                throw ConfigurationError.invalidAction("Host Action cannot name a script")
            }
        case .javascript:
            guard let script = command.script,
                  !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ConfigurationError.invalidAction("Scripted Action is missing its script")
            }
        }
        self.id = id
        self.pluginID = pluginID
        self.commandID = command.id
        self.title = command.title
        self.execution = command.execution
        self.isConfigurable = command.isConfigurable
        self.script = command.script
        self.deepLinkTemplate = command.deepLinkTemplate
        self.hostServiceID = command.hostServiceID
        self.input = input
    }

    public var scriptPath: String? { script }

    func with(id: ActionID? = nil, input: JSONValue? = nil) throws -> ActionConfiguration {
        try ActionConfiguration(storedID: id ?? self.id, pluginID: pluginID, command: declaredCommand,
                                input: input ?? self.input)
    }

    public func doesTheSame(as other: ActionConfiguration) -> Bool {
        pluginID == other.pluginID && commandID == other.commandID
            && execution == other.execution && isConfigurable == other.isConfigurable
            && script == other.script
            && deepLinkTemplate == other.deepLinkTemplate && hostServiceID == other.hostServiceID
            && input == other.input
    }

    public var declaredCommand: CommandDeclaration {
        CommandDeclaration(
            id: commandID,
            title: title,
            execution: execution,
            isConfigurable: isConfigurable,
            script: script,
            deepLinkTemplate: deepLinkTemplate,
            hostServiceID: hostServiceID
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case pluginID
        case commandID
        case title
        case execution
        case isConfigurable
        case script
        case deepLinkTemplate
        case hostServiceID
        case input
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
                storedID: container.decode(ActionID.self, forKey: .id),
                pluginID: container.decode(PluginID.self, forKey: .pluginID),
                command: CommandDeclaration(
                    id: container.decode(CommandID.self, forKey: .commandID),
                    title: container.decode(String.self, forKey: .title),
                    execution: container.decode(CommandExecution.self, forKey: .execution),
                    isConfigurable: container.decodeIfPresent(
                        Bool.self,
                        forKey: .isConfigurable
                    ) ?? true,
                    script: container.decodeIfPresent(String.self, forKey: .script),
                    deepLinkTemplate: container.decodeIfPresent(String.self, forKey: .deepLinkTemplate),
                    hostServiceID: container.decodeIfPresent(String.self, forKey: .hostServiceID)
                ),
            input: container.decode(JSONValue.self, forKey: .input)
        )
    }
}

public struct MenuItemConfiguration: Codable, Equatable, Hashable {
    public let primaryActionID: ActionID
    public let alias: String?
    public let icon: MenuItemOwnIcon?
    /// Colours the user's own icon or, without one, the default icon.
    public let iconColor: MenuItemIconColor?
    public let alternateActionIDs: [ActionID]
    /// Kept so an unticked Action can be enabled again later with its
    /// parameters.
    public let disabledAlternateActionIDs: [ActionID]
    public let alternateActionOrder: [ActionID]

    public init(
        primaryActionID: ActionID,
        alternateActionIDs: [ActionID] = [],
        disabledAlternateActionIDs: [ActionID] = [],
        alternateActionOrder: [ActionID]? = nil,
        alias: String? = nil,
        icon: MenuItemOwnIcon? = nil,
        iconColor: MenuItemIconColor? = nil
    ) throws {
        guard !primaryActionID.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConfigurationError.invalidMenu("Primary Action ID is empty")
        }
        let allAlternateActionIDs = alternateActionIDs + disabledAlternateActionIDs
        guard allAlternateActionIDs.allSatisfy({
            !$0.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else {
            throw ConfigurationError.invalidMenu("Alternate Action ID is empty")
        }
        guard Set(alternateActionIDs).count == alternateActionIDs.count else {
            throw ConfigurationError.invalidMenu("An Alternate Action is bound more than once")
        }
        guard Set(disabledAlternateActionIDs).count == disabledAlternateActionIDs.count else {
            throw ConfigurationError.invalidMenu("An Alternate Action is retained more than once")
        }
        guard Set(allAlternateActionIDs).count == allAlternateActionIDs.count else {
            throw ConfigurationError.invalidMenu("An Action cannot be both enabled and disabled")
        }
        guard !allAlternateActionIDs.contains(primaryActionID) else {
            throw ConfigurationError.invalidMenu(
                "An Action cannot be both Primary and Alternate"
            )
        }
        let resolvedAlternateActionOrder = alternateActionOrder ?? allAlternateActionIDs
        guard Set(resolvedAlternateActionOrder).count == resolvedAlternateActionOrder.count,
              Set(resolvedAlternateActionOrder) == Set(allAlternateActionIDs) else {
            throw ConfigurationError.invalidMenu("Alternate Action order does not match its Actions")
        }
        self.primaryActionID = primaryActionID
        self.alias = Self.normalizedAlias(alias)
        self.icon = icon?.normalized
        self.iconColor = iconColor
        self.alternateActionIDs = alternateActionIDs
        self.disabledAlternateActionIDs = disabledAlternateActionIDs
        self.alternateActionOrder = resolvedAlternateActionOrder
    }

    private init(copying item: Self, alias: String?, icon: MenuItemOwnIcon?, iconColor: MenuItemIconColor?) {
        self.primaryActionID = item.primaryActionID
        self.alias = Self.normalizedAlias(alias)
        self.icon = icon?.normalized
        self.iconColor = iconColor
        self.alternateActionIDs = item.alternateActionIDs
        self.disabledAlternateActionIDs = item.disabledAlternateActionIDs
        self.alternateActionOrder = item.alternateActionOrder
    }

    public func withAlias(_ alias: String?) -> Self {
        Self(copying: self, alias: alias, icon: icon, iconColor: iconColor)
    }

    public func withIconColor(_ iconColor: MenuItemIconColor?) -> Self {
        Self(copying: self, alias: alias, icon: icon, iconColor: iconColor)
    }

    public func withIcon(_ icon: MenuItemOwnIcon?) -> Self {
        Self(copying: self, alias: alias, icon: icon, iconColor: iconColor)
    }

    private static func normalizedAlias(_ alias: String?) -> String? {
        guard let alias else { return nil }
        let trimmedAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedAlias.isEmpty ? nil : trimmedAlias
    }

    public var allAlternateActionIDs: [ActionID] { alternateActionOrder }

    public var boundActionIDs: [ActionID] { [primaryActionID] + alternateActionOrder }

    private enum CodingKeys: String, CodingKey {
        case primaryActionID = "primary_action_id"
        case alias
        case icon
        case iconPicture = "icon_picture"
        case iconLucide = "icon_lucide"
        case iconColor = "icon_color"
        case alternateActionIDs = "alternate_action_ids"
        case disabledAlternateActionIDs = "disabled_alternate_action_ids"
        case alternateActionOrder = "alternate_action_order"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let alternateActionIDs = try container.decodeIfPresent(
            [ActionID].self,
            forKey: .alternateActionIDs
        ) ?? []
        let disabledAlternateActionIDs = try container.decodeIfPresent(
            [ActionID].self,
            forKey: .disabledAlternateActionIDs
        ) ?? []
        try self.init(
            primaryActionID: container.decode(ActionID.self, forKey: .primaryActionID),
            alternateActionIDs: alternateActionIDs,
            disabledAlternateActionIDs: disabledAlternateActionIDs,
            alternateActionOrder: container.decodeIfPresent(
                [ActionID].self,
                forKey: .alternateActionOrder
            ),
            alias: container.decodeIfPresent(String.self, forKey: .alias),
            icon: container.decodeIfPresent(String.self, forKey: .iconPicture).map(MenuItemOwnIcon.picture)
                ?? (try? container.decodeIfPresent(String.self, forKey: .iconLucide)).map(MenuItemOwnIcon.lucide)
                ?? container.decodeIfPresent(String.self, forKey: .icon).map(MenuItemOwnIcon.symbol),
            iconColor: (try? container.decodeIfPresent(String.self, forKey: .iconColor)).flatMap(MenuItemIconColor.init)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(primaryActionID, forKey: .primaryActionID)
        try container.encodeIfPresent(alias, forKey: .alias)
        try container.encodeIfPresent(icon?.symbolName, forKey: .icon)
        try container.encodeIfPresent(icon?.pictureName, forKey: .iconPicture)
        try container.encodeIfPresent(icon?.lucideName, forKey: .iconLucide)
        try container.encodeIfPresent(iconColor?.rawValue, forKey: .iconColor)
        try container.encode(alternateActionIDs, forKey: .alternateActionIDs)
        if !disabledAlternateActionIDs.isEmpty {
            try container.encode(disabledAlternateActionIDs, forKey: .disabledAlternateActionIDs)
        }
        if !alternateActionOrder.isEmpty {
            try container.encode(alternateActionOrder, forKey: .alternateActionOrder)
        }
    }
}

public struct MenuSlotConfiguration: Codable, Equatable, Hashable {
    public let item: MenuItemConfiguration?
    public let appOverrides: [AppBundleIdentifier: AppSlotOverride]
    public static var empty: Self { Self(item: nil) }

    public static func occupied(_ item: MenuItemConfiguration) -> Self {
        Self(item: item)
    }

    public init(item: MenuItemConfiguration?, appOverrides: [AppBundleIdentifier: AppSlotOverride] = [:]) {
        self.item = item
        self.appOverrides = appOverrides
    }

    public func item(for app: AppBundleIdentifier?) -> MenuItemConfiguration? {
        guard let app, let override = appOverrides[app] else { return item }
        return override.item
    }

    public var allItems: [MenuItemConfiguration] {
        [item].compactMap { $0 } + appOverrides.keys.sorted().compactMap { appOverrides[$0]?.item }
    }

    public func withItem(_ item: MenuItemConfiguration?) -> Self {
        Self(item: item, appOverrides: appOverrides)
    }

    public func withOverride(_ override: AppSlotOverride?, for app: AppBundleIdentifier) -> Self {
        var overrides = appOverrides
        overrides[app] = override
        return Self(item: item, appOverrides: overrides)
    }

    private enum CodingKeys: String, CodingKey {
        case item
        case appOverrides = "app_overrides"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let item = try container.decodeIfPresent(MenuItemConfiguration.self, forKey: .item)
        // Configurations saved before App Overrides have none.
        let overrides = try container.decodeIfPresent(
            [String: AppSlotOverride].self,
            forKey: .appOverrides
        ) ?? [:]
        var appOverrides: [AppBundleIdentifier: AppSlotOverride] = [:]
        for (rawApp, override) in overrides {
            guard let app = AppBundleIdentifier(validating: rawApp) else {
                throw ConfigurationError.invalidMenu("An App Override has no bundle identifier")
            }
            appOverrides[app] = override
        }
        self.init(item: item, appOverrides: appOverrides)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(item, forKey: .item)
        if !appOverrides.isEmpty {
            try container.encode(
                Dictionary(uniqueKeysWithValues: appOverrides.map { ($0.key.rawValue, $0.value) }),
                forKey: .appOverrides
            )
        }
    }
}

public struct MenuConfiguration: Codable, Equatable {
    public static let maximumSlotCount = 12

    public let slots: [MenuSlotConfiguration]
    public let appLayouts: [AppBundleIdentifier: [AppMenuSlot]]

    public var items: [MenuItemConfiguration] {
        slots.compactMap(\.item)
    }

    public init(items: [MenuItemConfiguration]) throws {
        try self.init(slots: items.map { MenuSlotConfiguration.occupied($0) })
    }

    public init(slots: [MenuSlotConfiguration]) throws {
        try self.init(slots: slots, appLayouts: [:])
    }

    init(slots: [MenuSlotConfiguration], appLayouts: [AppBundleIdentifier: [AppMenuSlot]]) throws {
        let validCounts = 1...Self.maximumSlotCount
        guard validCounts.contains(slots.count), appLayouts.values.allSatisfy({ validCounts.contains($0.count) }) else {
            throw ConfigurationError.invalidMenu("Menu must contain between 1 and \(Self.maximumSlotCount) Slots")
        }
        for (app, layout) in appLayouts {
            guard !slots.contains(where: { $0.appOverrides[app] != nil }) else {
                throw ConfigurationError.invalidMenu("An App cannot have two sets of Slot overrides")
            }
            var linked = Set<Int>()
            for slot in layout {
                if let index = slot.defaultIndex {
                    guard slots.indices.contains(index), linked.insert(index).inserted else {
                        throw ConfigurationError.invalidMenu("An App references a missing or repeated default Slot")
                    }
                } else if slot.replacement == nil {
                    throw ConfigurationError.invalidMenu("An added App Slot must hold a Menu Item or be explicitly empty")
                }
            }
        }
        self.slots = slots
        self.appLayouts = appLayouts
        var actionIDs = Set<ActionID>()
        for item in allItems {
            for actionID in item.boundActionIDs {
                guard actionIDs.insert(actionID).inserted else {
                    throw ConfigurationError.invalidMenu("An Action is bound more than once")
                }
            }
        }
    }

    public func slots(for app: AppBundleIdentifier?) -> [MenuSlotConfiguration] {
        if let app, let layout = appLayouts[app] {
            return layout.map { MenuSlotConfiguration(item: $0.item(in: slots)) }
        }
        return slots.map { MenuSlotConfiguration(item: $0.item(for: app)) }
    }

    public func appSlots(for app: AppBundleIdentifier) -> [AppMenuSlot] {
        appLayouts[app] ?? slots.indices.map { AppMenuSlot(defaultIndex: $0, replacement: slots[$0].appOverrides[app]) }
    }

    // Keep a single owner for each Action. Until the Slot arrangement changes,
    // an App's overrides stay on the default Slots in the original file format.
    func replacingAppSlots(_ layout: [AppMenuSlot]?, for app: AppBundleIdentifier) throws -> Self {
        var layouts = appLayouts
        let defaults: [MenuSlotConfiguration]
        if let layout, appLayouts[app]?.count != layout.count, layout.count == slots.count,
           slots.indices.allSatisfy({ layout[$0].defaultIndex == $0 }) {
            layouts[app] = nil
            defaults = slots.indices.map { slots[$0].withOverride(layout[$0].replacement, for: app) }
        } else {
            layouts[app] = layout
            defaults = slots.map { $0.withOverride(nil, for: app) }
        }
        return try Self(slots: defaults, appLayouts: layouts)
    }

    public var overriddenApps: [AppBundleIdentifier] {
        Set(slots.flatMap(\.appOverrides.keys)).union(appLayouts.keys).sorted()
    }

    public var overrideCount: Int {
        let shared = slots.reduce(0) { $0 + $1.appOverrides.count }
        return appLayouts.values.reduce(shared) { count, layout in
            let removed = slots.count - layout.compactMap(\.defaultIndex).count
            return count + max(1, removed + layout.filter { $0.replacement != nil }.count)
        }
    }

    public var allItems: [MenuItemConfiguration] {
        slots.flatMap(\.allItems) + appLayouts.keys.sorted().flatMap { app in
            appLayouts[app, default: []].compactMap { $0.replacement?.item }
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let saved = try container.decodeIfPresent([String: [AppMenuSlot]].self, forKey: .appLayouts) ?? [:]
        var layouts: [AppBundleIdentifier: [AppMenuSlot]] = [:]
        for (rawApp, layout) in saved {
            guard let app = AppBundleIdentifier(validating: rawApp) else {
                throw ConfigurationError.invalidMenu("An App layout has no bundle identifier")
            }
            layouts[app] = layout
        }
        try self.init(slots: container.decode([MenuSlotConfiguration].self, forKey: .slots), appLayouts: layouts)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(slots, forKey: .slots)
        if !appLayouts.isEmpty {
            try container.encode(Dictionary(uniqueKeysWithValues: appLayouts.map { ($0.key.rawValue, $0.value) }),
                                 forKey: .appLayouts)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case slots
        case appLayouts = "app_layouts"
    }
}

public struct HostConfiguration: Codable, Equatable {
    public let actions: [ActionConfiguration]
    public let menu: MenuConfiguration
    private let actionIndices: [ActionID: Int]

    public func action(with id: ActionID) -> ActionConfiguration? {
        actionIndices[id].map { actions[$0] }
    }

    public init(actions: [ActionConfiguration], menu: MenuConfiguration) throws {
        var indices = Dictionary<ActionID, Int>(minimumCapacity: actions.count)
        for (index, action) in actions.enumerated() {
            guard indices.updateValue(index, forKey: action.id) == nil else {
                throw ConfigurationError.invalidAction("Duplicate Action ID \(action.id.rawValue)")
            }
        }
        for item in menu.allItems {
            for actionID in item.boundActionIDs {
                guard indices[actionID] != nil else {
                    throw ConfigurationError.invalidMenu("Menu Item references an unknown Action")
                }
            }
        }
        self.actions = actions
        self.menu = menu
        self.actionIndices = indices
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            actions: container.decode([ActionConfiguration].self, forKey: .actions),
            menu: container.decode(MenuConfiguration.self, forKey: .menu)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case actions
        case menu
    }
}

public enum HostCommandExecutionError: Error, Equatable, CustomStringConvertible, LocalizedError {
    case invalidInput(String)
    case unavailable(String)
    case capabilityDenied(PluginCapability)
    case systemPermissionDenied(PluginSystemPermission)
    case failed(String)

    public var description: String {
        switch self {
        case .invalidInput(let message):
            return "Host Command input is invalid: \(message)"
        case .unavailable(let message):
            return FailureMessagePrefix.hostCommandUnavailable.rawValue + message
        case .capabilityDenied(let capability):
            return "Capability \(capability.rawValue) is not granted"
        case .systemPermissionDenied(let permission):
            return "System Permission \(permission.rawValue) is not granted"
        case .failed(let message):
            return FailureMessagePrefix.hostCommandFailed.rawValue + message
        }
    }

    public var errorDescription: String? { description }

    public var actionFailureCategory: ActionFailureCategory {
        switch self {
        case .invalidInput:
            return .invalidConfiguration
        case .unavailable:
            return .commandUnavailable
        case .capabilityDenied:
            return .capabilityDenied
        case .systemPermissionDenied:
            return .systemPermissionDenied
        case .failed:
            return .hostCommandFailed
        }
    }
}

public protocol HostCommandExecutor {
    func perform(_ command: HostCommand, input: JSONValue, for action: ActionConfiguration,
                 in package: PluginPackage) throws -> JSONValue
    func showToast(_ text: String, for action: ActionConfiguration) throws
    func showPluginSettings(for action: ActionConfiguration) throws
}

public struct HostActionRunner {
    private let executor: HostCommandExecutor
    private let scriptedExecutor: ScriptedActionExecutor?
    private let hostServiceBroker: PluginHostServiceBroker?
    private let resourceAvailability: ((ActionConfiguration) -> ActionUnavailableReason?)?
    private let pluginSettings: ((PluginManifest) -> [String: JSONValue])?

    public init(
        executor: HostCommandExecutor,
        scriptedExecutor: ScriptedActionExecutor? = nil,
        hostServiceBroker: PluginHostServiceBroker? = nil,
        resourceAvailability: ((ActionConfiguration) -> ActionUnavailableReason?)? = nil,
        pluginSettings: ((PluginManifest) -> [String: JSONValue])? = nil
    ) {
        self.executor = executor
        self.scriptedExecutor = scriptedExecutor
        self.hostServiceBroker = hostServiceBroker
        self.resourceAvailability = resourceAvailability
        self.pluginSettings = pluginSettings
    }

    public func invoke(
        _ action: ActionConfiguration,
        using registry: PluginRegistry,
        control: ActionExecutionControl = ActionExecutionControl(),
        delivering delivery: ViewEventDelivery = .actionStart
    ) -> ActionOutcome {
        invoke(action, using: registry, control: control, delivering: delivery, admittedKeepAwake: nil)
    }

    /// Prepares the actual Action entry before its dispatch queue runs. Only
    /// ongoing-effect starts bind owner/authority now; unrelated Commands
    /// retain their current availability/input behavior when they execute.
    public func prepareInvocation(_ action: ActionConfiguration, using registry: PluginRegistry) -> () -> ActionOutcome {
        guard action.hostServiceID == KeepAwakeAddition.id else {
            return { invoke(action, using: registry) }
        }
        guard let broker = hostServiceBroker as? CapabilityCheckedHostServiceBroker,
              let package = registry.package(for: action.pluginID),
              let admission = broker.keepAwakeAdmission(for: package) else {
            return { failure(for: action, category: .commandUnavailable,
                             message: "Keep Awake had no current owner when invoked", title: registry.title(of: action)) }
        }
        return {
            invoke(action, using: registry, control: ActionExecutionControl(), delivering: .actionStart,
                   admittedKeepAwake: admission)
        }
    }

    private func invoke(_ action: ActionConfiguration, using registry: PluginRegistry,
                        control: ActionExecutionControl, delivering delivery: ViewEventDelivery,
                        admittedKeepAwake: KeepAwakeAdmission?) -> ActionOutcome {
        let outcome = invokeRegistered(action, using: registry, control: control, delivering: delivery,
                                       admittedKeepAwake: admittedKeepAwake)
        if case .failed(let failure) = outcome.terminal {
            PluginRuntimeDiagnostics.actionFailure(failure, commandID: action.commandID)
        }
        return ActionOutcome(actionID: outcome.actionID, pluginID: outcome.pluginID,
                             title: registry.title(of: action), terminal: outcome.terminal)
    }

    private func invokeRegistered(_ action: ActionConfiguration, using registry: PluginRegistry,
                                  control: ActionExecutionControl, delivering delivery: ViewEventDelivery,
                                  admittedKeepAwake: KeepAwakeAdmission?) -> ActionOutcome {
        switch registry.availability(
            for: action,
            resourceAvailability: resourceAvailability
        ) {
        case .available:
            if action.hostServiceID != nil {
                guard let package = registry.package(for: action.pluginID) else {
                    return unavailable(action, .pluginMissing)
                }
                return invokeCatalogueCommand(action, in: package, executor: executor, broker: hostServiceBroker,
                                              admittedKeepAwake: admittedKeepAwake)
            }
            guard let scriptedExecutor,
                  let package = registry.package(for: action.pluginID) else {
                return failure(
                    for: action,
                    category: .helperUnavailable,
                    message: "No Plugin helper is configured"
                )
            }
            do {
                let manifest = package.manifest
                let action = try manifest.commands.first(where: { $0.id == action.commandID }).map { command in
                    try action.withInput(manifest.effectiveInput(
                        for: command, actionInput: action.input, settings: pluginSettings?(manifest) ?? [:]
                    ))
                } ?? action
                return ActionOutcome(
                    actionID: action.id,
                    pluginID: action.pluginID,
                    title: action.title,
                    terminal: .succeeded(try scriptedExecutor.execute(
                        action,
                        in: package,
                        using: hostServiceBroker,
                        control: control,
                        delivering: delivery
                    ))
                )
            } catch let error as PluginHostServiceError {
                return failure(for: action, category: error.actionFailureCategory, message: error.localizedDescription)
            } catch let error as PluginRuntimeError {
                return failure(
                    for: action,
                    category: error.failureCategory,
                    message: error.localizedDescription
                )
            } catch {
                return failure(
                    for: action,
                    category: .scriptedActionFailed,
                    message: error.localizedDescription
                )
            }
        case .unavailable(let reason):
            return unavailable(action, reason)
        }
    }

    private func unavailable(_ action: ActionConfiguration, _ reason: ActionUnavailableReason) -> ActionOutcome {
        failure(for: action, category: .commandUnavailable, message: reason.description, unavailable: reason)
    }

    private func failure(
        for action: ActionConfiguration,
        category: ActionFailureCategory,
        message: String,
        title: String? = nil,
        unavailable: ActionUnavailableReason? = nil
    ) -> ActionOutcome {
        ActionOutcome(
            actionID: action.id,
            pluginID: action.pluginID,
            title: title ?? action.title,
            terminal: .failed(ActionFailure(
                pluginID: action.pluginID,
                actionID: action.id,
                category: category,
                message: message,
                unavailable: unavailable
            ))
        )
    }
}
