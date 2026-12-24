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
