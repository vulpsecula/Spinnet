import Foundation

public extension PluginManifest {
    func declares(_ capability: PluginCapability, for commandID: CommandID) -> Bool {
        capabilities.contains(capability) && (scope(for: capability)?.commandIDs.contains(commandID) ?? true)
    }

    func requiredCapabilities(for command: CommandDeclaration) -> [PluginCapability] {
        let command = self.command(command.id) ?? command
        if command.execution == .javascript { return capabilities.filter { declares($0, for: command.id) } }
        var required = capabilityScopes.filter { $0.commandIDs.contains(command.id) }.map(\.capability)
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
            || capabilities.contains(.pinFocusedWindow)
            || capabilities.contains(.insertIntoFocusedApp) || capabilities.contains(.navigateFilePanels)
            || command.hostServiceID.flatMap(HostServiceCatalogue.operation)?.systemPermission?.checked == .accessibility {
            permissions.append(.accessibility)
        }
        if capabilities.contains(.captureScreen) || capabilities.contains(.pinFocusedWindow) {
            permissions.append(.screenRecording)
        }
        return permissions
    }
}
