import Foundation

/// Host-owned interpretation of the supported manifest contract. Scripted
/// Commands can request every declared Host Service; declarative Commands
/// expose only the operations the Host actually executes.
public extension PluginManifest {
    func declares(_ capability: PluginCapability, for commandID: CommandID) -> Bool {
        capabilities.contains(capability) && (scope(for: capability)?.commandIDs.contains(commandID) ?? true)
    }

    /// Every Capability `command` may use: all a script's declared ones, and
    /// for a scriptless Command those of the operation it names.
    func requiredCapabilities(for command: CommandDeclaration) -> [PluginCapability] {
        // A saved Action records only which Command it runs; what the
        // manifest gives that Command is read from its declaration.
        let command = self.command(command.id) ?? command
        if command.execution == .javascript { return capabilities.filter { declares($0, for: command.id) } }
        var required = capabilityScopes.filter { $0.commandIDs.contains(command.id) }.map(\.capability)
        if let capability = command.hostCommand?.requiredCapability, !required.contains(capability) { required.append(capability) }
        if let operation = command.hostServiceID.flatMap(HostServiceCatalogue.operation), operation.isOffered(at: .command) {
            for capability in operation.capabilities(for: command, of: self) where !required.contains(capability) {
                required.append(capability)
            }
        }
        return required
    }

    func requiredSystemPermissions(for command: CommandDeclaration) -> [PluginSystemPermission] {
        systemPermissions(for: requiredCapabilities(for: command), command: command)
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
