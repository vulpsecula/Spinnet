import Foundation

/// A value passing this check acquires no authority: registration, authority
/// and resources are checked again at execution.
enum CommandInputValidation {
    static func problem(with input: JSONValue, for command: CommandDeclaration,
                        in manifest: PluginManifest?) -> String? {
        if command.execution == .host {
            let valid: Bool
            if let operation = command.hostServiceID.flatMap(HostServiceCatalogue.operation),
                      operation.isOffered(at: .command) {
                valid = operation.id == HostServiceCatalogue.deepLinkOperation
                    || operation.acceptsConfiguredInput(input, for: command)
            } else {
                valid = false
            }
            if !valid { return "Configuration input is invalid for Command \(command.id.rawValue)" }
        }
        if let field = command.configurationField, !field.isValidInput(input) {
            return "\(command.title): \(field.inputRequirement ?? "The value is invalid.")"
        }
        if !(manifest?.acceptsActionInput(input, for: command) ?? command.acceptsConfigurationFieldsInput(input)) {
            return "\(command.title): Fill in every setting with one of its offered values."
        }
        if command.execution == .javascript, (try? JSONEncoder().encode(input)) == nil {
            return "Configuration input is invalid for Command \(command.id.rawValue)"
        }
        return nil
    }
}
