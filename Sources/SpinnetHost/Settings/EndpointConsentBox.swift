import SpinnetCore

/// Secrets typed into `credential` fields. The field's value in the Action is
/// only the credential reference; the secret goes to the Host's credential
/// store on Save and is never part of the Action.
enum CredentialFieldSecrets {
    static func typed(for commands: [CommandDeclaration], inputs: [CommandID: JSONValue],
                      secrets: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for command in commands {
            guard case .object(let members)? = inputs[command.id] else { continue }
            for field in command.configurationFields where field.kind == .credential {
                guard let key = field.key, case .string(let reference)? = members[key],
                      let secret = secrets[reference], !secret.isEmpty else { continue }
                result[reference] = secret
            }
        }
        return result
    }
}
