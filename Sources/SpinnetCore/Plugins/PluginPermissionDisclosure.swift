import Foundation

/// Host-owned interpretation of the supported manifest contract. Scripted
/// Commands can request every declared Host Service; declarative Commands
/// expose only the operations the Host actually executes.
public extension PluginManifest {
    func declares(_ capability: PluginCapability, for commandID: CommandID) -> Bool {
        capabilities.contains(capability) && (scope(for: capability)?.commandIDs.contains(commandID) ?? true)
    }

    func optionalCapabilities(forCommand command: CommandDeclaration) -> [PluginCapability] {
        guard command.execution == .javascript else { return [] }
        return optionalCapabilities.filter { declares($0, for: command.id) }
    }

    func requiredCapabilities(for command: CommandDeclaration, input: JSONValue? = nil) -> [PluginCapability] {
        if command.execution == .javascript {
            return capabilities.filter {
                (scope(for: $0)?.commandIDs.contains(command.id) ?? true)
                    && !optionalCapabilities(forCommand: command).contains($0)
            }
        }
        var required = capabilityScopes.filter { $0.commandIDs.contains(command.id) }.map(\.capability)
        if let capability = command.hostCommand?.requiredCapability, !required.contains(capability) { required.append(capability) }
        // A Command naming a catalogue ID needs what its operation needs as a
        // Command, which is nothing where the user configures the target.
        if let operation = command.hostServiceID.flatMap(HostServiceCatalogue.operation), operation.isOffered(at: .command) {
            for capability in operation.commandCapabilities where !required.contains(capability) { required.append(capability) }
        }
        if command.hostCommand == .copyText, input == nil || input == .null {
            if !required.contains(.readSelectedText) { required.append(.readSelectedText) }
        }
        return required
    }

    func requiredSystemPermissions(for command: CommandDeclaration, input: JSONValue? = nil) -> [PluginSystemPermission] {
        systemPermissions(for: requiredCapabilities(for: command, input: input), command: command)
    }

    /// System Permissions a Command may need if it asks to use optional
    /// access. This is disclosure only; availability still checks required
    /// access through `requiredSystemPermissions`.
    func declaredSystemPermissions(for command: CommandDeclaration, input: JSONValue? = nil) -> [PluginSystemPermission] {
        systemPermissions(for: requiredCapabilities(for: command, input: input)
            + optionalCapabilities(forCommand: command), command: command)
    }

    func optionalSystemPermissions(for command: CommandDeclaration) -> [PluginSystemPermission] {
        systemPermissions(for: optionalCapabilities(forCommand: command), command: command)
    }

    private func systemPermissions(for capabilities: [PluginCapability], command: CommandDeclaration) -> [PluginSystemPermission] {
        var permissions: [PluginSystemPermission] = []
        if capabilities.contains(.readSelectedText) || capabilities.contains(.positionFocusedWindow)
            || capabilities.contains(.insertIntoFocusedApp) || capabilities.contains(.navigateFilePanels)
            || command.hostCommand?.requiredSystemPermission == .accessibility
            || command.hostServiceID.flatMap(HostServiceCatalogue.operation)?.systemPermission?.checked == .accessibility {
            permissions.append(.accessibility)
        }
        if capabilities.contains(.captureScreen) {
            permissions.append(.screenRecording)
        }
        return permissions
    }
}

public enum PluginConsentGroup: String, CaseIterable {
    case reads = "Reads"
    case monitors = "Monitors"
    case contacts = "Contacts"
    case controls = "Controls"
    case changes = "Changes"
    case systemAccess = "System Access"
}

public struct PluginPermissionDisclosure {
    public let manifest: PluginManifest
    public let commands: [CommandDeclaration]
    public let inputs: [CommandID: JSONValue]

    /// Hosts the user added to the contact scope, disclosed with the declared ones.
    public let consentedHTTPSHosts: [String]

    public init(manifest: PluginManifest, commandIDs: Set<CommandID>? = nil, inputs: [CommandID: JSONValue] = [:],
                consentedHTTPSHosts: [String] = []) {
        self.manifest = manifest
        self.inputs = inputs
        self.consentedHTTPSHosts = consentedHTTPSHosts
        commands = manifest.commands.filter { commandIDs?.contains($0.id) ?? true }
    }

    public func details(for group: PluginConsentGroup, appName: (String) -> String? = { _ in nil },
                        scriptingDisclosure: (String) -> String = { "\($0): anything \($0) lets scripts do, such as reading and changing its content" }) -> String {
        let scopes = manifest.capabilityScopes.filter { scope in
            scope.commandIDs.contains { id in commands.contains { $0.id == id } } && scope.capability.consentGroup == group
        }
        var sections = scopes.map { scope in
                let affected = commands.filter { scope.commandIDs.contains($0.id) }.map(\.title).joined(separator: ", ")
                var lines = ["\(scope.capability.title) — Commands: \(affected)", explanation(for: scope)]
                let optionalCommands = commands.filter {
                    manifest.optionalCapabilities(forCommand: $0).contains(scope.capability)
                }
                if !optionalCommands.isEmpty {
                    lines.append("Optional for these Commands: they remain available without this grant; the Host skips the operation that needs it.")
                }
                if !scope.dataTypes.isEmpty { lines.append("Data types: " + scope.dataTypes.joined(separator: ", ")) }
                lines.append(scope.includesExistingHostData ? "Includes existing Host-held data retained before this grant." : "No existing Host-held history access.")
                if !scope.httpsHosts.isEmpty { lines.append("HTTPS hosts: " + scope.httpsHosts.joined(separator: ", ")) }
                if scope.capability == .contactHTTPS, !consentedHTTPSHosts.isEmpty {
                    lines.append("Hosts you added: " + consentedHTTPSHosts.joined(separator: ", "))
                }
                for tool in scope.reviewedTools {
                    lines.append("\(tool.tool): \(tool.operations.joined(separator: ", ")); package kinds: \(tool.kinds.joined(separator: ", "))")
                }
                for app in scope.externalApps {
                    let label = app.displayName == app.bundleID ? app.bundleID : "\(app.displayName) (\(app.bundleID))"
                    if app.scripting {
                        lines.append(scriptingDisclosure(appName(app.bundleID) ?? app.displayName))
                    }
                    // Every link the Plugin may open is listed, so a changed
                    // template is a changed disclosure.
                    if !app.deepLinkTemplates.isEmpty {
                        lines.append("\(label) links, opened without bringing it forward:")
                        for template in app.deepLinkTemplates {
                            let values = template.parameters.map(\.disclosure).joined(separator: "; ")
                            lines.append(template.url + (values.isEmpty ? "" : " (\(values))"))
                        }
                    }
                }
                if !scope.capability.isSupportedByHostServices { lines.append("Host Service not available in this version; affected Commands remain unavailable.") }
                return lines.joined(separator: "\n")
            }
        if let implicit = implicitDetails(for: group) { sections.append(implicit) }
        return sections.isEmpty ? "None" : sections.joined(separator: "\n\n")
    }

    private func explanation(for scope: PluginCapabilityScope) -> String {
        guard scope.capability == .readReviewedTools else { return scope.capability.explanation }
        let operations = Set(scope.reviewedTools.filter { $0.tool == "homebrew" }.flatMap(\.operations))
        var lines = ["Read the declared Homebrew data through reviewed Host operations."]
        if operations.contains("vulnerabilities") {
            lines.append("Vulnerability checks send installed upstream repository identities and source versions to api.osv.dev.")
        } else if operations.contains("vulnerabilityDetail") {
            lines.append("Advisory details send the selected advisory identifier to api.osv.dev.")
        }
        if operations.contains("packageAnalytics") {
            lines.append("Selected-package analytics contacts formulae.brew.sh.")
        }
        if scope.reviewedTools.contains(where: { tool in
            tool.tool == "homebrew" && tool.kinds.contains("formula")
                && tool.operations.contains(where: { ["previewInstall", "previewUpgrade", "previewUpgradeAll"].contains($0) })
        }) {
            lines.append("Previews may send selected formula names and planned bottle versions to ghcr.io for download metadata.")
        }
        lines.append("Reads never install, upgrade or change source trust.")
        return lines.joined(separator: " ")
    }

    private func implicitDetails(for group: PluginConsentGroup) -> String? {
        let names: (PluginCapability) -> String = { capability in
            guard self.manifest.scope(for: capability) == nil else { return "" }
            return self.commands.filter {
                self.manifest.requiredCapabilities(for: $0, input: self.inputs[$0.id]).contains(capability)
                    || self.manifest.optionalCapabilities(forCommand: $0).contains(capability)
            }.map(\.title).joined(separator: ", ")
        }
        let optionalNote: (PluginCapability) -> String = { capability in
            let affected = self.commands.filter {
                self.manifest.optionalCapabilities(forCommand: $0).contains(capability)
            }.map(\.title).joined(separator: ", ")
            return affected.isEmpty ? "" : "\nOptional for Commands: \(affected). They remain available without this grant; requests that need this Capability are denied."
        }
        switch group {
        case .reads:
            var lines: [String] = []
            if manifest.capabilities.contains(.readSelectedText), !names(.readSelectedText).isEmpty {
                lines.append("Selected text (text only). Commands: \(names(.readSelectedText)). No access to existing Host-held history.\(optionalNote(.readSelectedText))")
            }
            if manifest.capabilities.contains(.readFrontmostApp), !names(.readFrontmostApp).isEmpty {
                lines.append("\(PluginCapability.readFrontmostApp.explanation) Commands: \(names(.readFrontmostApp)).\(optionalNote(.readFrontmostApp))")
            }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        case .changes:
            guard manifest.capabilities.contains(.writeClipboard), !names(.writeClipboard).isEmpty else { return nil }
            return "Replace current clipboard text. Commands: \(names(.writeClipboard)).\(optionalNote(.writeClipboard))"
        case .systemAccess:
            let lines = PluginSystemPermission.allCases.compactMap { permission -> String? in
                let affected = commands.filter {
                    manifest.declaredSystemPermissions(for: $0, input: inputs[$0.id]).contains(permission)
                }.map(\.title)
                guard !affected.isEmpty else { return nil }
                let optional = commands.filter {
                    manifest.optionalSystemPermissions(for: $0).contains(permission)
                }.map(\.title)
                let optionalNote = optional.isEmpty ? "" : " Optional access for \(optional.joined(separator: ", ")) still needs this permission when used."
                return "\(permission.title) — \(affected.joined(separator: ", ")). Granted separately to Spinnet in macOS System Settings.\(optionalNote)"
            }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        case .monitors, .contacts: return nil
        case .controls:
            var affected = commands.compactMap { command -> String? in
                // A Command naming a catalogue ID that needs no Capability
                // acts on what the user configures, as the internal adapter's do.
                if let id = command.hostServiceID, let operation = HostServiceCatalogue.operation(id),
                   operation.commandCapabilities.isEmpty, operation.namespace != "host" {
                    return "\(command.title): \(id) (target configured per Menu Item)"
                }
                guard let operation = command.hostCommand, operation.captureSource == nil,
                      ![HostCommand.copyText, .presentFeedback, .openDeepLink].contains(operation) else { return nil }
                return "\(command.title): \(operation.rawValue) (target configured per Menu Item)"
            }
            if manifest.capabilities.contains(.positionFocusedWindow), !names(.positionFocusedWindow).isEmpty {
                affected.append("Move and resize the focused window. Commands: \(names(.positionFocusedWindow)). No other window or app content is read.\(optionalNote(.positionFocusedWindow))")
            }
            if manifest.capabilities.contains(.openURL), !names(.openURL).isEmpty {
                affected.append("Open http and https links in a browser. Commands: \(names(.openURL)). The website receives the link, including any text in it; the Plugin receives nothing back.\(optionalNote(.openURL))")
            }
            if manifest.capabilities.contains(.navigateFilePanels), !names(.navigateFilePanels).isEmpty {
                affected.append("\(PluginCapability.navigateFilePanels.explanation) Commands: \(names(.navigateFilePanels)).\(optionalNote(.navigateFilePanels))")
            }
            if manifest.capabilities.contains(.openLocalPath), !names(.openLocalPath).isEmpty {
                affected.append("\(PluginCapability.openLocalPath.explanation) Commands: \(names(.openLocalPath)).\(optionalNote(.openLocalPath))")
            }
            if manifest.capabilities.contains(.keepAwake), !names(.keepAwake).isEmpty {
                affected.append("\(PluginCapability.keepAwake.explanation) Commands: \(names(.keepAwake)).\(optionalNote(.keepAwake))")
            }
            if manifest.capabilities.contains(.quitFrontmostApp), !names(.quitFrontmostApp).isEmpty {
                affected.append("\(PluginCapability.quitFrontmostApp.explanation) Commands: \(names(.quitFrontmostApp)).\(optionalNote(.quitFrontmostApp))")
            }
            if manifest.capabilities.contains(.captureScreen), !names(.captureScreen).isEmpty {
                affected.append("Start a screenshot that Spinnet takes, then copies or saves to a folder you chose. Commands: \(names(.captureScreen)). The Plugin never receives the image.\(optionalNote(.captureScreen))")
            }
            return affected.isEmpty ? nil : affected.joined(separator: "\n")
        }
    }
}

public extension PluginCapability {
    var consentGroup: PluginConsentGroup {
        switch self {
        case .readSelectedText, .readCurrentClipboard, .readClipboardHistory: return .reads
        case .writeClipboard: return .changes
        case .monitorClipboard: return .monitors
        case .contactHTTPS: return .contacts
        case .controlExternalApp, .positionFocusedWindow, .navigateFilePanels: return .controls
        case .openURL, .openLocalPath: return .controls
        case .captureScreen: return .controls
        case .insertIntoFocusedApp: return .changes
        case .readFrontmostApp, .readReviewedTools, .readSystemStatus: return .reads
        case .quitFrontmostApp, .keepAwake, .runReviewedToolTasks: return .controls
        }
    }
}
