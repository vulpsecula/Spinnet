import Foundation

public extension PluginManifest {
    var defaultPrimaryCommand: CommandDeclaration? {
        preset.defaultPrimaryCommandID.flatMap(command) ?? commands.first
    }

    var identityIcon: IconDeclaration? { icon ?? defaultPrimaryCommand?.icon }

    var representedApp: String? {
        guard icon?.picture?.isTemplate == false else { return nil }
        let apps = Set(capabilityScopes.flatMap { $0.externalApps.map(\.bundleID) })
        return apps.count == 1 ? apps.first : nil
    }
}

public enum ActionTarget: Equatable, Sendable {
    case path(URL)
    case app(bundleID: String)
    case website(URL)

    public init?(command: CommandDeclaration, input: JSONValue) {
        guard command.execution == .host, command.isConfigurable else { return nil }
        guard let id = command.hostServiceID, let operation = HostServiceCatalogue.operation(id) else { return nil }
        func target(_ member: String) -> String? {
            let value = CommandInputValue.string(in: operation.commandInput(for: command, actionInput: input), keys: [member])
            guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
        switch id {
        case "open.url":
            guard let text = target("url"), let url = try? OpenableURL.validate(text) else { return nil }
            self = .website(url)
        case "open.path":
            guard let text = target("path") else { return nil }
            self = .path(ActionResourceAvailability.fileURL(for: text))
        case "open.application":
            guard let text = target("application") else { return nil }
            self = ActionResourceAvailability.looksLikePath(text)
                ? .path(ActionResourceAvailability.fileURL(for: text)) : .app(bundleID: text)
        default:
            return nil
        }
    }
}

public extension InstalledPlugins {
    func websites(of actions: [ActionConfiguration]) -> [URL] {
        actions.compactMap { action in
            guard let command = command(for: action), command.icon == nil,
                  case .website(let url)? = ActionTarget(command: command, input: action.input) else { return nil }
            return url
        }
    }
}
