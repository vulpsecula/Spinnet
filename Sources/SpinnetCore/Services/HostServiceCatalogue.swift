import Foundation

/// Where a Plugin names a Host Service in the current catalogue.
public enum HostServiceEntryPoint: String, CaseIterable, Hashable {
    /// A script calls it inside its invocation: `spinnet.<id>(input)` or
    /// `requestHostService("<id>", input)`.
    case call
    /// A manifest Command runs it directly by naming it in `host_command`;
    /// no helper starts.
    case command
    /// A page or item action performs it on the user's gesture
    /// (`collections`).
    case viewAction = "view_action"
    /// An answer to a gesture requests it, performed after the answer
    /// commits (`host_operations`).
    case request
    /// A member of the answer itself is it: `toast` and `close`.
    case answer
    /// The Host sends it for a view: a Host-Fetched Section's request.
    case source
}

/// How the catalogue offers a Host Service at one entry point.
public enum HostServiceOffering: Hashable {
    /// Offered at this entry point under its catalogue ID.
    case offered
    /// Kept for a later revision or another ticket; naming it there is
    /// refused.
    case reserved
    case notOffered

    public var isOffered: Bool {
        if case .offered = self { return true }
        return false
    }
}

/// The System Permission a Host Service needs at every entry point.
/// Automation is asked for by macOS itself when an Apple Event is sent, so
/// the Host does not check it beforehand.
public enum HostServiceSystemPermission: String, Hashable {
    case accessibility
    case screenRecording = "screen_recording"
    case automation

    /// The permission the Host checks before performing the service.
    public var checked: PluginSystemPermission? {
        switch self {
        case .accessibility: return .accessibility
        case .screenRecording: return .screenRecording
        case .automation: return nil
        }
    }
}

/// A category a Host Service fails with, the same at every entry point.
public enum HostServiceFailure: String, Hashable {
    case capabilityDenied = "capability_denied"
    case systemPermissionDenied = "system_permission_denied"
    case automationPermissionDenied = "automation_permission_denied"
    case appScriptFailed = "app_script_failed"
    case timedOut = "timed_out"
    case externalAppNotRunning = "external_app_not_running"
    case automationPermissionNeeded = "automation_permission_needed"
    case externalAppMissing = "external_app_missing"
    case externalAppOperationUnsupported = "external_app_operation_unsupported"
    case hostServiceFailed = "host_service_failed"
    case storageLimitExceeded = "storage_limit_exceeded"
    /// `host_operations`' failure for an insertion whose target changed.
    case insertionTargetChanged = "insertion_target_changed"
    case toolBusy = "tool_busy", packageNotFound = "package_not_found", sourceNotAllowed = "source_not_allowed", alreadyInstalled = "already_installed", notOutdated = "not_outdated", taskNotFound = "task_not_found", taskFinished = "task_finished", planChanged = "plan_changed"
    case toolMissing = "tool_missing", toolTimedOut = "tool_timed_out", toolFailed = "tool_failed", outputTooLarge = "output_too_large"
}

/// One Host Service of the Plugin API catalogue, under its one
/// `namespace.verb` ID: what it needs, how it fails, where it is offered,
/// and the internal execution adapters it uses.
public struct HostServiceDefinition: Hashable {
    public let id: String
    /// Kept for a later revision or ticket: offered nowhere yet.
    public let isReserved: Bool
    public let capabilities: [PluginCapability]
    public let systemPermission: HostServiceSystemPermission?
    public let failures: [HostServiceFailure]
    /// The one required string member a bare string stands for, if any.
    public let primaryMember: String?
    /// The members its input object may have; empty when it takes none.
    public let inputMembers: [String]
    /// Only the entry points the catalogue states; any other is not offered.
    public let entryPoints: [HostServiceEntryPoint: HostServiceOffering]
    /// The Capabilities its Command form needs, when they differ from
    /// `capabilities`: a Command's input is what the user configured
    /// (decision N7).
    public let commandCapabilityOverride: [PluginCapability]?
    /// It reaches what the user is working on, opens something or controls an
    /// App, so a script gets it only while it answers the user.
    public let needsUserAction: Bool
    /// Internal execution adapters; their raw names are not public IDs.
    public let serviceAdapters: [PluginHostService]
    public let commandAdapters: [HostCommand]

    /// The area of Spinnet's domain it belongs to.
    public var namespace: String { String(id.prefix { $0 != "." }) }

    public func offering(at entryPoint: HostServiceEntryPoint) -> HostServiceOffering {
        entryPoints[entryPoint] ?? .notOffered
    }

    public func isOffered(at entryPoint: HostServiceEntryPoint) -> Bool { offering(at: entryPoint).isOffered }

    /// The Capabilities a Command naming it needs for input the user
    /// configured.
    public var commandCapabilities: [PluginCapability] { commandCapabilityOverride ?? capabilities }

    /// The Capabilities `command` of `manifest` needs, which names it. What
    /// the manifest gives is the Plugin's choice, not the user's, so it needs
    /// what a script's call does.
    public func capabilities(for command: CommandDeclaration, of manifest: PluginManifest) -> [PluginCapability] {
        inputGiven(by: manifest, to: command).isEmpty ? commandCapabilities : capabilities
    }

    /// Every value `manifest` itself gives a member of `command`'s input:
    /// fixed, as the Preset's default, or offered as a choice. A saved Action
    /// keeps only which Command it runs, so all of it is read from the
    /// declaration, whichever copy of the Command is asked about.
    public func inputGiven(by manifest: PluginManifest, to command: CommandDeclaration) -> [String: [JSONValue]] {
        let command = manifest.command(command.id) ?? command
        var given: [String: [JSONValue]] = [:]
        func give(_ member: String?, _ value: JSONValue) {
            if case .string(let text) = value, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
            guard let member, value != .null, given[member]?.contains(value) != true else { return }
            given[member, default: []].append(value)
        }
        if case .object(let fixed)? = command.fixedInput { fixed.forEach { give($0.key, $0.value) } }
        if let configured = manifest.preset.defaultInputs[command.id] {
            if case .object(let members) = commandInput(for: command, actionInput: configured) {
                members.forEach { give($0.key, $0.value) }
            } else {
                give(primaryMember ?? inputMembers.first, commandInput(for: command, actionInput: configured))
            }
        }
        for choice in command.configurationField?.choices ?? [] { give(primaryMember ?? inputMembers.first, .string(choice)) }
        for field in command.configurationFields {
            for choice in field.choices { give(memberFilledByFields ?? field.key, .string(choice)) }
        }
        return given
    }
}

/// Current Host Services and their public catalogue IDs. Internal adapters
/// implement the operations without exposing their raw names to Plugins.
public enum HostServiceCatalogue {
    public static let catalogueIDsOnly = PluginInterfaceMember.behaviour("catalogue_ids_only")

    public static let members: [PluginInterfaceMember] =
        operations.filter { $0.isOffered(at: .call) }.map { .hostService($0.id) }
        + operations.filter { $0.isOffered(at: .command) }.map { .hostCommand($0.id) }
        + [catalogueIDsOnly.name, "primary_member_shorthand", "command_fixed_input", "configured_input_authority",
           "operation_failures_at_every_entry_point", "screen_capture_preferences", "namespaced_sdk"]
            .map(PluginInterfaceMember.behaviour)

    public static func operation(_ id: String) -> HostServiceDefinition? { operations.first { $0.id == id } }

    /// Public IDs implemented by this internal Host Service adapter.
    public static func ids(replacing service: PluginHostService) -> [String] {
        operations.filter { $0.serviceAdapters.contains(service) }.map(\.id)
    }

    /// Public IDs implemented by this internal Command adapter.
    /// The copy adapter implements selection.copy and clipboard.write.
    public static func ids(replacing command: HostCommand) -> [String] {
        operations.filter { $0.commandAdapters.contains(command) }.map(\.id)
    }

    // MARK: - The operations

    private static let calledOnly: [HostServiceEntryPoint: HostServiceOffering] = [
        .call: .offered, .command: .notOffered, .viewAction: .notOffered, .request: .notOffered
    ]
    private static let performed: [HostServiceEntryPoint: HostServiceOffering] = [
        .call: .offered, .command: .offered, .viewAction: .offered, .request: .offered
    ]
    private static let commandOnly: [HostServiceEntryPoint: HostServiceOffering] = [
        .call: .notOffered, .command: .offered, .viewAction: .reserved, .request: .reserved
    ]
    private static let failures: [HostServiceFailure] = [.capabilityDenied, .hostServiceFailed]
    private static let permissionFailures: [HostServiceFailure] = [.capabilityDenied, .systemPermissionDenied, .hostServiceFailed]
    private static let keystrokeFailures: [HostServiceFailure] = [.systemPermissionDenied, .hostServiceFailed]

    private static func define(
        _ id: String, _ entryPoints: [HostServiceEntryPoint: HostServiceOffering],
        capabilities: [PluginCapability] = [], permission: HostServiceSystemPermission? = nil,
        failures: [HostServiceFailure] = [.hostServiceFailed], primary: String? = nil, input: [String] = [],
        commandCapabilities: [PluginCapability]? = nil, needsUserAction: Bool = false,
        services: [PluginHostService] = [], commands: [HostCommand] = []
    ) -> HostServiceDefinition {
        HostServiceDefinition(id: id, isReserved: false, capabilities: capabilities, systemPermission: permission,
                              failures: failures, primaryMember: primary, inputMembers: input,
                              entryPoints: entryPoints, commandCapabilityOverride: commandCapabilities,
                              needsUserAction: needsUserAction, serviceAdapters: services, commandAdapters: commands)
    }

    private static func reserve(_ id: String, at reserved: [HostServiceEntryPoint],
                                source: Bool = false) -> HostServiceDefinition {
        var entryPoints: [HostServiceEntryPoint: HostServiceOffering] = [:]
        for entryPoint in [HostServiceEntryPoint.call, .command, .viewAction, .request] {
            entryPoints[entryPoint] = reserved.contains(entryPoint) ? .reserved : .notOffered
        }
        if source { entryPoints[.source] = .reserved }
        return HostServiceDefinition(id: id, isReserved: true, capabilities: [], systemPermission: nil,
                                     failures: [.hostServiceFailed], primaryMember: nil, inputMembers: [],
                                     entryPoints: entryPoints, commandCapabilityOverride: nil,
                                     needsUserAction: false, serviceAdapters: [], commandAdapters: [])
    }

    /// Every operation, offered or reserved, in the catalogue's order.
    public static let operations: [HostServiceDefinition] = [
        define("host.toast", [.call: .notOffered, .command: .offered, .viewAction: .notOffered, .request: .notOffered, .answer: .offered],
               primary: "text", input: ["text"], commands: [.presentFeedback]),
        define("host.closeView", [.call: .notOffered, .command: .notOffered, .viewAction: .notOffered,
                                  .request: .notOffered, .answer: .offered]),
        define("host.showPluginSettings", [.call: .notOffered, .command: .offered, .viewAction: .offered,
                                           .request: .offered]),
        reserve("host.confirm", at: [.request]),
        reserve("host.launchCommand", at: [.viewAction, .request]),

        define("selection.readText", calledOnly, capabilities: [.readSelectedText], permission: .accessibility,
               failures: permissionFailures, input: ["best_effort"], needsUserAction: true, services: [.readSelectedText]),
        define("selection.replace", [.call: .offered, .command: .reserved, .viewAction: .offered, .request: .offered],
               capabilities: [.insertIntoFocusedApp], permission: .accessibility,
               failures: permissionFailures + [.insertionTargetChanged], primary: "text", input: ["text"],
               services: [.insertText]),
        define("selection.copy", commandOnly, permission: .accessibility, failures: keystrokeFailures,
               commands: [.copyText]),
        define("selection.cut", commandOnly, permission: .accessibility, failures: keystrokeFailures,
               commands: [.cutText]),
        define("selection.paste", commandOnly, permission: .accessibility, failures: keystrokeFailures,
               commands: [.pasteText]),
        reserve("selection.readFinderItems", at: [.call]),

        define("keyboard.press", commandOnly, permission: .accessibility, failures: keystrokeFailures,
               input: ["key", "key_code", "modifiers", "bundle_id"], commands: [.invokeKeyboardShortcut]),

        define("clipboard.read", calledOnly, capabilities: [.readCurrentClipboard], failures: failures,
               needsUserAction: true, services: [.readCurrentClipboard]),
        define("clipboard.write", performed, capabilities: [.writeClipboard], failures: failures, primary: "text",
               input: ["text"], needsUserAction: true, services: [.writeClipboard], commands: [.copyText]),

        define("clipboardHistory.read", calledOnly, capabilities: [.readClipboardHistory], failures: failures,
               input: ["offset"], needsUserAction: true, services: [.readClipboardHistory]),
        define("clipboardHistory.readContent", calledOnly, capabilities: [.readClipboardHistory], failures: failures,
               input: ["entry_id", "offset", "length"], needsUserAction: true, services: [.readClipboardHistoryContent]),
        define("clipboardHistory.show", [.call: .offered, .command: .offered, .viewAction: .offered, .request: .offered],
               needsUserAction: true, services: [.presentClipboardHistory]),

        define("open.url", performed, capabilities: [.openURL], failures: failures, primary: "url", input: ["url", "application"],
               commandCapabilities: [], needsUserAction: true, services: [.openURL], commands: [.openURL]),
        define("open.path", [.call: .offered, .command: .offered, .viewAction: .offered, .request: .offered],
               capabilities: [.openLocalPath], failures: failures, primary: "path", input: ["path", "application"],
               commandCapabilities: [], needsUserAction: true, services: [.openLocalPath], commands: [.openFile, .openFolder]),
        define("open.application", [.call: .offered, .command: .offered, .viewAction: .offered, .request: .offered],
               capabilities: [.openLocalPath], failures: failures, primary: "application", input: ["application"],
               commandCapabilities: [], needsUserAction: true, commands: [.openApplication]),
        reserve("open.reveal", at: [.call, .command, .viewAction, .request]),

        define("apps.runScript", [.call: .offered, .command: .notOffered, .viewAction: .notOffered, .request: .notOffered, .source: .notOffered],
               capabilities: [.controlExternalApp], permission: .automation,
               failures: [.capabilityDenied, .automationPermissionDenied, .automationPermissionNeeded, .externalAppNotRunning, .externalAppMissing, .appScriptFailed, .hostServiceFailed, .timedOut],
               input: ["script", "handler", "arguments"], needsUserAction: true, services: [.runAppScript]),
        define("apps.openDeepLink", [.call: .offered, .command: .offered, .viewAction: .offered, .request: .offered],
               capabilities: [.openAppLinks], failures: [.capabilityDenied, .externalAppMissing, .hostServiceFailed],
               input: ["template", "parameters"], needsUserAction: true, services: [.openDeepLink], commands: [.openDeepLink]),
        // The App in front and its exits (#83), appended to the current interface. Quit
        // presses the App's ⌘Q item through Accessibility, but Force Quit,
        // under the same ID, needs no System Permission; Close always
        // presses its ⌘W item.
        define(CurrentAppAddition.frontmostID, [.call: .offered, .command: .notOffered, .viewAction: .notOffered,
                                                .request: .notOffered],
               capabilities: [.readFrontmostApp], failures: failures, needsUserAction: true, services: []),
        define(CurrentAppAddition.quitID, [.call: .notOffered, .command: .reserved, .viewAction: .offered,
                                           .request: .offered],
               capabilities: [.quitFrontmostApp], failures: permissionFailures, input: ["target", "force"]),
        define(CurrentAppAddition.closeID, [.call: .notOffered, .command: .reserved, .viewAction: .offered,
                                            .request: .offered],
               capabilities: [.quitFrontmostApp], permission: .accessibility, failures: permissionFailures,
               input: ["target"]),

        define("system.runShortcut", [.call: .reserved, .command: .offered, .viewAction: .reserved, .request: .reserved],
               primary: "name", input: ["name", "input"], commands: [.invokeShortcut]),
        define("system.runService", [.call: .reserved, .command: .offered, .viewAction: .reserved, .request: .reserved],
               primary: "name", input: ["name", "input"], commands: [.invokeService]),
        define(KeepAwakeAddition.id, [.call: .notOffered, .command: .offered, .viewAction: .offered, .request: .offered],
               capabilities: [.keepAwake], failures: failures, input: ["mode", "seconds", "target"]),
        define(SystemMetrics.id, [.call: .offered, .source: .offered, .command: .notOffered, .viewAction: .notOffered, .request: .notOffered], capabilities: [.readSystemStatus], failures: failures, input: ["metrics"]),

        define("window.read", calledOnly, capabilities: [.positionFocusedWindow], permission: .accessibility,
               failures: permissionFailures, needsUserAction: true, services: [.readFocusedWindow]),
        define("window.setFrame", calledOnly, capabilities: [.positionFocusedWindow], permission: .accessibility,
               failures: permissionFailures, input: ["x", "y", "width", "height"], needsUserAction: true,
               services: [.setFocusedWindowFrame]),
        define("window.toggleFullScreen", [.call: .offered, .command: .offered, .viewAction: .reserved, .request: .reserved],
               capabilities: [.positionFocusedWindow], permission: .accessibility, failures: permissionFailures,
               needsUserAction: true, services: [.toggleFocusedWindowFullScreen]),
        define("window.restore", [.call: .offered, .command: .offered, .viewAction: .reserved, .request: .reserved],
               capabilities: [.positionFocusedWindow], permission: .accessibility, failures: permissionFailures,
               needsUserAction: true, services: [.restoreFocusedWindowFrame]),
        define("window.goToFolder", calledOnly, capabilities: [.navigateFilePanels], permission: .accessibility,
               failures: permissionFailures, primary: "path", input: ["path"], needsUserAction: true,
               services: [.goToFolderInFilePanel]),

        define("screen.capture", [.call: .offered, .command: .offered, .viewAction: .reserved, .request: .reserved],
               capabilities: [.captureScreen], permission: .screenRecording, failures: permissionFailures,
               primary: "source", input: ["source", "copy_to_clipboard", "save"], needsUserAction: true,
               services: [.captureScreen], commands: [.captureArea, .captureFullScreen, .captureWindow]),

        define("http.request", [.call: .offered, .command: .notOffered, .viewAction: .notOffered, .request: .notOffered,
                                .source: .offered],
               capabilities: [.contactHTTPS], failures: failures, services: [.httpsRequest]),

        define("text.detectLanguage", calledOnly, primary: "text", input: ["text"], services: [.detectLanguage]),

        define("storage.get", calledOnly, primary: "key", input: ["key"], services: [.getStorageValue]),
        define("storage.set", calledOnly, failures: [.hostServiceFailed, .storageLimitExceeded], input: ["key", "value"],
               services: [.setStorageValue]),
        define("storage.remove", calledOnly, primary: "key", input: ["key"], services: [.removeStorageValue]),
        define("storage.keys", calledOnly, services: [.listStorageKeys]),
        define("storage.clear", calledOnly, services: [.clearStorage]),

        define(KeepAwakeAddition.listID, [.call: .offered, .source: .offered, .command: .notOffered, .viewAction: .notOffered, .request: .notOffered]),
        define(KeepAwakeAddition.stopID, [.call: .notOffered, .command: .notOffered, .viewAction: .offered, .request: .offered],
               input: ["id"]),
        define(ReviewedToolReads.id, [.call: .offered, .source: .offered, .command: .notOffered, .viewAction: .notOffered, .request: .notOffered], capabilities: [.readReviewedTools],
               failures: [.capabilityDenied, .hostServiceFailed, .toolMissing, .toolTimedOut, .toolFailed, .outputTooLarge],
               input: ["tool", "operation", "kind", "greedy", "query", "names", "name", "tap", "target", "id", "offset"]),
        define(ReviewedServicesAddition.id, [.call: .notOffered, .source: .notOffered, .command: .offered, .viewAction: .offered, .request: .offered], capabilities: [.readReviewedTools], failures: [.capabilityDenied, .hostServiceFailed, .toolMissing, .toolTimedOut, .toolFailed, .outputTooLarge], input: ["tool", "presentation"]),
        define(ReviewedToolTasksAddition.id, [.call: .notOffered, .command: .notOffered, .viewAction: .offered, .request: .offered], capabilities: [.runReviewedToolTasks],
               failures: [.capabilityDenied, .hostServiceFailed, .toolMissing, .toolFailed, .toolBusy, .packageNotFound, .sourceNotAllowed, .alreadyInstalled, .notOutdated, .taskNotFound, .taskFinished, .planChanged],
               input: ["tool", "operation", "kind", "name", "names", "tap", "target", "zap", "greedy", "pruneAll", "days"])
    ]
}

// MARK: - Refusals

/// Why the Host refuses the name a Plugin gives a Host Service. The message
/// names the operation by its ID and, for an internal adapter name, the ID to use
/// instead. A Command's refusal is what the Library shows; a call's ends the
/// invocation with `host_service_failed`.
public enum HostServiceRefusal: Error, Equatable, LocalizedError {
    /// Where the name was given: a script's call, or a manifest Command.
    public enum Use: Equatable {
        case call
        case command(CommandID, plugin: String)
    }

    /// An internal adapter name was used in place of a public catalogue ID.
    case internalName(String, replacements: [String], use: Use)
    /// The ID is reserved where it was named.
    case reserved(String, use: Use)
    /// The catalogue does not offer the ID where it was named.
    case notOffered(String, use: Use)
    /// No operation of the catalogue has this ID.
    case notCatalogued(String, use: Use)
    /// A Command names an operation it may run, with input it may not give.
    case invalidCommand(CommandID, plugin: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case let .internalName(name, replacements, .call):
            return "\(name) is an internal adapter name; call "
                + replacements.joined(separator: " or ")
        case let .internalName(name, replacements, .command(command, plugin)):
            return "Command \(command.rawValue) of \(plugin) names internal adapter \(name); use "
                + "\(replacements.joined(separator: " or "))."
        case let .reserved(id, .call):
            return "\(id) is reserved: scripts cannot call it"
        case let .reserved(id, .command(command, plugin)):
            return "Command \(command.rawValue) of \(plugin) names \(id), which is reserved and cannot run "
                + "as a Command."
        case let .notOffered(id, .call):
            let hint = HostServiceCatalogue.operation(id)?.isOffered(at: .command) == true ? "; a Command can run it" : ""
            return "\(id) cannot be called from a script\(hint)"
        case let .notOffered(id, .command(command, plugin)):
            return "Command \(command.rawValue) of \(plugin) names \(id), which cannot run as a Command."
        case let .notCatalogued(name, .call):
            return "\(name) is not a Host Service of the Plugin API catalogue"
        case let .notCatalogued(name, .command(command, plugin)):
            return "Command \(command.rawValue) of \(plugin) names \(name), which is not a Host Service of the Plugin "
                + "API catalogue."
        case let .invalidCommand(command, plugin, reason):
            return "Command \(command.rawValue) of \(plugin): \(reason)."
        }
    }
}

// MARK: - Commands

public extension HostServiceCatalogue {
    /// The operation a Command opens a Deep Link Template with, which names
    /// its template in `deep_link_template` as the internal adapter's `deep_link.open` does.
    static let deepLinkOperation = "apps.openDeepLink"

    /// Why `name` cannot be used at `entryPoint`: reserved there, not
    /// offered there, or not an ID at all.
    static func refusal(for name: String, at entryPoint: HostServiceEntryPoint,
                        use: HostServiceRefusal.Use) -> HostServiceRefusal {
        guard let operation = operation(name) else { return .notCatalogued(name, use: use) }
        return operation.offering(at: entryPoint) == .reserved ? .reserved(name, use: use) : .notOffered(name, use: use)
    }

    /// Validates scriptless Commands at review, registration and execution:
    /// every Command names an offered catalogue ID with its allowed input.
    static func checkCommands(of manifest: PluginManifest, under contracts: PluginInterfaceContracts) throws {
        for command in manifest.commands where command.execution == .host {
            let use = HostServiceRefusal.Use.command(command.id, plugin: manifest.name)
            if let adapter = command.hostCommand {
                throw HostServiceRefusal.internalName(adapter.rawValue, replacements: ids(replacing: adapter), use: use)
            }
            guard let id = command.hostServiceID else { continue }
            guard contracts.permits(.hostCommand(id), declaredBy: manifest) else {
                throw refusal(for: id, at: .command, use: use)
            }
            guard let operation = operation(id), operation.isOffered(at: .command) else {
                throw HostServiceRefusal.notCatalogued(id, use: use)
            }
            try operation.check(command, of: manifest)
        }
    }
}

extension HostServiceDefinition {
    /// The members a Command must fix itself: what it captures, or which
    /// External App operation it sends.
    var membersACommandFixes: [String] {
        switch id {
        case "screen.capture": return ["source"]
        default: return []
        }
    }

    /// The input member configuration fields fill, keyed by their own
    /// names, rather than naming members themselves.
    var memberFilledByFields: String? {
        switch id {
        case HostServiceCatalogue.deepLinkOperation: return "parameters"
        default: return nil
        }
    }

    /// A Command fixes some members of the input in `input` and configures
    /// the rest, never one member both ways; a single configuration field
    /// supplies the primary member, or the whole input of an operation with
    /// none. It needs the Capabilities the operation needs as a Command, and
    /// what the manifest gives it keeps to the rules of a script's call.
    func check(_ command: CommandDeclaration, of manifest: PluginManifest) throws {
        func invalid(_ reason: String) -> HostServiceRefusal {
            .invalidCommand(command.id, plugin: manifest.name, reason: reason)
        }
        var fixed: [String: JSONValue] = [:]
        switch command.fixedInput {
        case nil: break
        case .object(let members)?: fixed = members
        default: throw invalid("\(id)'s input is an object of its members")
        }
        if let unknown = fixed.keys.sorted().first(where: { !inputMembers.contains($0) }) {
            throw invalid("\(id) takes no input member \(unknown)")
        }
        if id == HostServiceCatalogue.deepLinkOperation, fixed["template"] != nil {
            throw invalid("\(id) names its template in deep_link_template")
        }
        if command.configurationField != nil {
            if let primary = primaryMember {
                if fixed[primary] != nil { throw invalid("\(id)'s \(primary) is both fixed and configured") }
            } else if inputMembers.isEmpty {
                throw invalid("\(id) takes no input to configure")
            } else if !fixed.isEmpty {
                throw invalid("\(id)'s input is both fixed and configured")
            }
        }
        for key in command.configurationFields.compactMap(\.key) {
            if let filled = memberFilledByFields {
                if fixed[filled] != nil { throw invalid("\(id)'s \(filled) is both fixed and configured") }
                continue
            }
            guard inputMembers.contains(key) else { throw invalid("\(id) takes no input member \(key)") }
            if fixed[key] != nil { throw invalid("\(id)'s \(key) is both fixed and configured") }
        }
        if let missing = membersACommandFixes.first(where: { fixed[$0] == nil }) {
            throw invalid("\(id) needs \(missing) in the Command's input")
        }
        if id == "screen.capture", case .string(let source)? = fixed["source"], ScreenCaptureSource(rawValue: source) == nil {
            throw invalid("\(id) captures an area, fullscreen or a window, not \(source)")
        }
        let given = inputGiven(by: manifest, to: command)
        if onlyTheUserGivesInput, command.fixedInput != nil || !given.isEmpty {
            throw invalid("only the user chooses what \(id) runs, so a manifest gives it no input")
        }
        for case .string(let app) in given["bundle_id"] ?? [] where RefusedApps.contains(app) {
            throw invalid("\(id) presses no keys in \(app), which runs whatever it is told to")
        }
        if let capability = capabilities(for: command, of: manifest).first(where: { !manifest.declares($0, for: command.id) }) {
            throw invalid("\(id) needs Capability \(capability.rawValue)" + (given.isEmpty ? "" : " for the input its manifest gives"))
        }
        if id == "open.url" {
            for case .string(let link) in given["url"] ?? [] {
                do {
                    _ = try OpenableURL.validate(link)
                } catch PluginHostServiceError.invalidInput(let reason) {
                    throw invalid("\(id) cannot open \(link) for its manifest: \(reason)")
                }
            }
        }
    }

    /// A Shortcut or a Service can do anything, so what runs is never a
    /// manifest's choice.
    private var onlyTheUserGivesInput: Bool { ["system.runShortcut", "system.runService"].contains(id) }
}

// MARK: - Calls

public extension PluginInterfaceContracts {
    /// Resolves a public catalogue ID or returns its refusal. Internal names,
    /// reserved IDs and operations unavailable to calls fail consistently.
    func resolve(_ call: PluginRuntimeHostServiceCall,
                 declaredBy manifest: PluginManifest) throws -> Result<PluginRuntimeHostServiceRequest, PluginHostServiceError> {
        func refuse(_ refusal: HostServiceRefusal) -> Result<PluginRuntimeHostServiceRequest, PluginHostServiceError> {
            .failure(.unavailable(refusal.localizedDescription))
        }
        if let adapter = PluginHostService(rawValue: call.name), adapter.usesInternalName {
            return refuse(.internalName(call.name, replacements: HostServiceCatalogue.ids(replacing: adapter), use: .call))
        }
        guard permits(.hostService(call.name), declaredBy: manifest),
              let operation = HostServiceCatalogue.operation(call.name), operation.isOffered(at: .call) else {
            return refuse(HostServiceCatalogue.refusal(for: call.name, at: .call, use: .call))
        }
        do {
            let (service, input) = try operation.callImplementation(of: call.input)
            try HomebrewAutoremove.check(input, service: call.name, manifest: manifest, contracts: self)
            return .success(PluginRuntimeHostServiceRequest(invocationID: call.invocationID, actionID: call.actionID,
                                                            requestID: call.requestID, service: service, input: input,
                                                            operation: operation.id))
        } catch let error as PluginHostServiceError {
            return .failure(error)
        }
    }
}

public extension PluginRuntimeHostServiceRequest {
    /// Performs the request, so that invalid input is reported in the words
    /// of the ID the Plugin called rather than of the internal Host Service
    /// that performs it.
    func namingItsOperation<T>(_ perform: () throws -> T) throws -> T {
        do {
            return try perform()
        } catch PluginHostServiceError.invalidInput(let message) where operation != nil {
            throw PluginHostServiceError.invalidInput(message.replacingOccurrences(of: service.rawValue, with: operation!))
        }
    }
}

extension HostServiceDefinition {
    /// The internal Host Service that performs a call of this operation, and
    /// the input as that service takes it. A bare string or an object of the
    /// primary member alone are the same call (`primary_member_shorthand`);
    /// `screen.capture` with only a source follows the user's screenshot
    /// preferences (decision N9), which its Host Service performs for a
    /// request naming the operation.
    func callImplementation(of input: JSONValue) throws -> (PluginHostService, JSONValue) {
        let service: PluginHostService
        switch id {
        case "open.application":
            // Launching an application by path is already what
            // `open_local_path` grants (design 6.3).
            service = .openLocalPath
        case ReviewedServicesAddition.id: service = .showReviewedServices
        case SystemMetrics.id: service = .systemMetrics
        case ReviewedToolReads.id: service = .reviewedToolRead
        case KeepAwakeAddition.id: service = .keepAwakeEffect
        case KeepAwakeAddition.listID: service = .listActivities
        case KeepAwakeAddition.stopID: service = .stopActivity
        case CurrentAppAddition.frontmostID:
            service = .identifyFrontmostApp
        default:
            guard serviceAdapters.count == 1 else {
                throw PluginHostServiceError.unavailable("\(id) has no implementation for a call")
            }
            service = serviceAdapters[0]
        }
        if try namesApplicationToOpenIn(id, input) { return (service, input) }
        guard let primary = primaryMember else { return (service, input) }
        let value: JSONValue
        if case .string = input {
            value = input
        } else if case .object(let members) = input, members.count == 1, let member = members[primary],
                  case .string = member {
            value = member
        } else if id == "screen.capture" {
            // The adapter reads explicit capture options.
            return (service, input)
        } else {
            throw PluginHostServiceError.invalidInput("\(id) expects \(primary) as a string, or an object of \(primary) alone")
        }
        return (service, id == "screen.capture" ? .object([primary: value]) : value)
    }
}

// MARK: - Running a Command

/// Performs what a scriptless Command naming a catalogue ID needs besides a
/// Host Service: an internal Host Command's effect with the input the
/// catalogue gives it, a toast near the pointer, and the Plugin's settings.
/// The Host's executor checks the Command's current authority itself, as it
/// does for an internal Host Command.
public protocol CatalogueCommandExecutor: HostCommandExecutor {
    /// Performs `command`'s effect with `input` for `action`, whose Command
    /// names a catalogue ID that the internal adapter performs as `command`.
    func perform(_ command: HostCommand, input: JSONValue, for action: ActionConfiguration,
                 in package: PluginPackage) throws -> JSONValue
    /// `host.toast`: a short message near the pointer (decision N2).
    func showToast(_ text: String, for action: ActionConfiguration) throws
    /// `host.showPluginSettings`: the Plugin's own Plugin Settings sheet.
    func showPluginSettings(for action: ActionConfiguration) throws
}

/// What running one catalogue Command comes to, with the input as the
/// implementation takes it.
enum HostServiceCommandStep: Equatable {
    case hostCommand(HostCommand, JSONValue)
    case hostService(PluginHostService, JSONValue)
    case toast(String)
    case pluginSettings
}

extension HostServiceDefinition {
    /// Validates configured native input without opening a resource or querying
    /// the desktop. The current Command resolves fixed/configured members first;
    /// the native adapter then applies its existing input grammar.
    func acceptsConfiguredInput(_ input: JSONValue, for command: CommandDeclaration) -> Bool {
        let resolved = commandInput(for: command, actionInput: input)
        guard let step = try? commandStep(input: resolved, isDirectory: { _ in false }) else { return false }
        switch step {
        case .hostCommand(let adapter, let value): return adapter.isValidInput(value)
        case .toast(let text): return HostCommand.presentFeedback.isValidInput(.string(text))
        case .hostService, .pluginSettings: return true
        }
    }

    /// The operation's input for an Action of `command`: the Command's fixed
    /// members, then the configured ones. A single configuration field gives
    /// the primary member, or the whole input of an operation without one;
    /// configuration fields give the members they are keyed by.
    func commandInput(for command: CommandDeclaration, actionInput: JSONValue) -> JSONValue {
        var members: [String: JSONValue] = [:]
        if case .object(let fixed)? = command.fixedInput { members = fixed }
        if !command.configurationFields.isEmpty {
            let keys = Set(command.configurationFields.compactMap(\.key))
            let configured: [String: JSONValue]
            if case .object(let values) = actionInput { configured = values.filter { keys.contains($0.key) } } else { configured = [:] }
            if let filled = memberFilledByFields {
                members[filled] = .object(configured)
            } else {
                members.merge(configured) { _, new in new }
            }
        } else if actionInput != .null {
            if let primary = primaryMember {
                if case .object(let values) = actionInput, let value = values[primary] {
                    members[primary] = value
                } else {
                    members[primary] = actionInput
                }
            } else if case .object(let values) = actionInput {
                members.merge(values) { _, new in new }
            } else {
                return actionInput
            }
        }
        guard !members.isEmpty else { return .null }
        if let primary = primaryMember, members.count == 1, let value = members[primary], id != "screen.capture" {
            return value
        }
        return .object(members)
    }

    /// The native implementation for this operation's Command
    /// form, given its `input`. `isDirectory` says whether a path names an
    /// existing folder, so `open.path` opens whichever exists.
    func commandStep(input: JSONValue, isDirectory: (String) -> Bool) throws -> HostServiceCommandStep {
        func primaryText() throws -> String {
            switch input {
            case .string(let text): return text
            case .object(let members):
                if let primary = primaryMember, case .string(let text)? = members[primary] { return text }
            default: break
            }
            throw PluginHostServiceError.invalidInput("\(id) expects \(primaryMember ?? "its input") as text")
        }
        switch id {
        case ReviewedServicesAddition.id:
            try ReviewedServicesAddition.validate(input); return .hostService(.showReviewedServices, input)
        case KeepAwakeAddition.id: return .hostService(.keepAwakeEffect, input)
        case "host.toast": return .toast(try primaryText())
        case "host.showPluginSettings": return .pluginSettings
        case "selection.copy": return .hostCommand(.copyText, .null)
        case "selection.cut": return .hostCommand(.cutText, .null)
        case "selection.paste": return .hostCommand(.pasteText, .null)
        case "keyboard.press": return .hostCommand(.invokeKeyboardShortcut, input)
        case "clipboard.write": return .hostCommand(.copyText, .string(try primaryText()))
        case "clipboardHistory.show": return .hostService(.presentClipboardHistory, .null)
        case "open.url":
            if try namesApplicationToOpenIn(id, input) { return .hostCommand(.openURL, input) }
            return .hostCommand(.openURL, .string(try primaryText()))
        case "open.path":
            let path = try primaryText()
            return .hostCommand(isDirectory(path) ? .openFolder : .openFile,
                                try namesApplicationToOpenIn(id, input) ? input : .string(path))
        case "open.application": return .hostCommand(.openApplication, .string(try primaryText()))
        case "system.runShortcut": return .hostCommand(.invokeShortcut, input)
        case "system.runService": return .hostCommand(.invokeService, input)
        case "window.toggleFullScreen": return .hostService(.toggleFocusedWindowFullScreen, .null)
        case "window.restore": return .hostService(.restoreFocusedWindowFrame, .null)
        case "screen.capture":
            // Only a source: the user's screenshot preferences decide, as
            // they do for the internal adapter's three capture Commands (decision N9).
            if case .object(let members) = input, members.count == 1, case .string(let raw)? = members["source"],
               let source = ScreenCaptureSource(rawValue: raw) {
                switch source {
                case .area: return .hostCommand(.captureArea, .null)
                case .fullScreen: return .hostCommand(.captureFullScreen, .null)
                case .window: return .hostCommand(.captureWindow, .null)
                }
            }
            return .hostService(.captureScreen, input)
        default:
            throw PluginHostServiceError.unavailable("\(id) cannot run as a Command")
        }
    }
}

extension HostActionRunner {
    /// Runs a Command naming catalogue ID `action.hostServiceID`: no helper
    /// starts; the operation's input is assembled from the Command and the
    /// Action, and performed by the native Host Service or Command adapter. A failure is the operation's category, the same as
    /// a call's (design 6.5).
    func invokeCatalogueCommand(_ action: ActionConfiguration, in package: PluginPackage,
                                executor: HostCommandExecutor, broker: PluginHostServiceBroker?,
                                admittedKeepAwake: KeepAwakeAdmission? = nil) -> ActionOutcome {
        do {
            guard let id = action.hostServiceID, let operation = HostServiceCatalogue.operation(id),
                  operation.isOffered(at: .command),
                  let command = package.manifest.commands.first(where: { $0.id == action.commandID }) else {
                throw PluginHostServiceError.unavailable("\(action.hostServiceID ?? action.commandID.rawValue) cannot run as a Command")
            }
            let result: JSONValue
            let step: HostServiceCommandStep
            if id == HostServiceCatalogue.deepLinkOperation {
                step = .hostService(.openDeepLink, try package.manifest.deepLinkRequest(for: action).input)
            } else {
                step = try operation.commandStep(input: operation.commandInput(for: command, actionInput: action.input),
                                                 isDirectory: Self.isExistingFolder)
            }
            switch step {
            case .hostService(let service, let input):
                guard let broker else { throw PluginHostServiceError.unavailable("No Host Service broker is configured") }
                let request = PluginRuntimeHostServiceRequest(invocationID: UUID().uuidString, actionID: action.id,
                                                              service: service, input: input, operation: id)
                result = try request.namingItsOperation {
                    if id == KeepAwakeAddition.id, let admittedKeepAwake {
                        guard let effectBroker = broker as? CapabilityCheckedHostServiceBroker else {
                            throw PluginHostServiceError.unavailable("Keep Awake has no ownership-aware broker")
                        }
                        return try effectBroker.execute(request: request, for: package, action: action,
                                                        admittedOwner: admittedKeepAwake)
                    }
                    return try broker.execute(request: request, for: package, action: action)
                }
            case .hostCommand(let hostCommand, let input):
                result = try catalogueExecutor(executor).perform(hostCommand, input: input, for: action, in: package)
            case .toast(let text):
                try catalogueExecutor(executor).showToast(text, for: action)
                result = .null
            case .pluginSettings:
                try catalogueExecutor(executor).showPluginSettings(for: action)
                result = .null
            }
            return ActionOutcome(actionID: action.id, pluginID: action.pluginID, title: package.manifest.title(of: action),
                                 terminal: .succeeded(result))
        } catch {
            let category: ActionFailureCategory
            switch error {
            case HostCommandExecutionError.capabilityDenied, PluginHostServiceError.capabilityDenied:
                category = .capabilityDenied
            case HostCommandExecutionError.systemPermissionDenied, PluginHostServiceError.systemPermissionDenied:
                category = .systemPermissionDenied
            case let error as PluginHostServiceError:
                category = error.actionFailureCategory
            default:
                category = .hostServiceFailed
            }
            return ActionOutcome(actionID: action.id, pluginID: action.pluginID, title: package.manifest.title(of: action),
                                 terminal: .failed(ActionFailure(pluginID: action.pluginID, actionID: action.id,
                                                                 category: category, message: error.localizedDescription)))
        }
    }

    private func catalogueExecutor(_ executor: HostCommandExecutor) throws -> CatalogueCommandExecutor {
        guard let executor = executor as? CatalogueCommandExecutor else {
            throw PluginHostServiceError.unavailable("This Host cannot run catalogue Commands")
        }
        return executor
    }

    private static func isExistingFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
