import Foundation

public extension PluginManifest {
    /// The Command a Menu Item made from the Preset runs unless the user
    /// chooses another.
    var defaultPrimaryCommand: CommandDeclaration? {
        preset.defaultPrimaryCommandID.flatMap(command) ?? commands.first
    }

    /// What identifies the Plugin in the Library, and in the Slots its Preset
    /// is placed in: its Plugin Icon, else its default Command's icon.
    var identityIcon: IconDeclaration? { icon ?? defaultPrimaryCommand?.icon }

    /// The bundle identifier of the one App the Plugin stands for: it
    /// controls that App alone and pictures it in full colour. The installed
    /// App's own icon then takes the place of the packaged picture.
    var representedApp: String? {
        guard icon?.picture?.isTemplate == false else { return nil }
        let apps = Set(capabilityScopes.flatMap { $0.externalApps.map(\.bundleID) })
        return apps.count == 1 ? apps.first : nil
    }
}

/// What an Action opens, when the user chose it: something with an icon of
/// its own that tells one such Menu Item from another.
public enum ActionTarget: Equatable, Sendable {
    /// A file, folder or App bundle.
    case path(URL)
    case app(bundleID: String)
    case website(URL)

    /// Nil for a Command that opens nothing the user configures, or whose
    /// input is missing or malformed.
    public init?(command: CommandDeclaration, input: JSONValue) {
        guard command.execution == .host, command.isConfigurable else { return nil }
        let kind: HostCommand, value: String?
        if let id = command.hostServiceID, let operation = HostServiceCatalogue.operation(id) {
            let resolved = operation.commandInput(for: command, actionInput: input)
            switch id {
            case "open.url": (kind, value) = (.openURL, CommandInputValue.string(in: resolved, keys: ["url"]))
            case "open.path": (kind, value) = (.openFile, CommandInputValue.string(in: resolved, keys: ["path"]))
            case "open.application":
                (kind, value) = (.openApplication, CommandInputValue.string(in: resolved, keys: ["application"]))
            default: return nil
            }
        } else if let hostCommand = command.hostCommand {
            (kind, value) = (hostCommand, CommandInputValue.string(in: input, keys: hostCommand.valueKeys))
        } else {
            return nil
        }
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        switch kind {
        case .openURL:
            guard let url = try? OpenableURL.validate(text) else { return nil }
            self = .website(url)
        case .openFile, .openFolder:
            self = .path(ActionResourceAvailability.fileURL(for: text))
        case .openApplication:
            self = ActionResourceAvailability.looksLikePath(text)
                ? .path(ActionResourceAvailability.fileURL(for: text)) : .app(bundleID: text)
        default:
            return nil
        }
    }
}

public extension InstalledPlugins {
    /// The websites the configured `actions` open and show the icon of.
    func websites(of actions: [ActionConfiguration]) -> [URL] {
        actions.compactMap { action in
            guard let command = command(for: action), command.icon == nil,
                  case .website(let url)? = ActionTarget(command: command, input: action.input) else { return nil }
            return url
        }
    }
}
