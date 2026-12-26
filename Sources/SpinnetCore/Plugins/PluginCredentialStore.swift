import Foundation

/// A Plugin never reads a secret: its configuration and requests hold only a
/// reference, looked up under the Plugin's own identity.
public protocol PluginCredentialStore: AnyObject {
    func secret(for pluginID: PluginID, reference: String) throws -> String?
    func setSecret(_ secret: String, for pluginID: PluginID, reference: String) throws
    func removeSecret(for pluginID: PluginID, reference: String) throws
    func removeAllSecrets(for pluginID: PluginID) throws
    func secrets(for pluginID: PluginID) throws -> [String: String]
    func secretCount(for pluginID: PluginID) -> Int
    func pluginIDsWithSecrets() throws -> [PluginID]
    func hasSecret(for pluginID: PluginID, reference: String) -> Bool
}

public extension PluginCredentialStore {
    func removeAllSecrets(for pluginID: PluginID) throws {
        throw ConfigurationError.persistence("This credential store cannot remove every Plugin credential")
    }

    func secrets(for pluginID: PluginID) throws -> [String: String] {
        throw ConfigurationError.persistence("This credential store cannot list every Plugin credential")
    }

    func secretCount(for pluginID: PluginID) -> Int { (try? secrets(for: pluginID))?.count ?? 0 }

    func pluginIDsWithSecrets() throws -> [PluginID] { [] }

    func hasSecret(for pluginID: PluginID, reference: String) -> Bool {
        ((try? secret(for: pluginID, reference: reference)) ?? nil) != nil
    }
}

public enum PluginCredentialReference {
    public static func isValid(_ reference: String) -> Bool {
        !reference.isEmpty && reference.count <= 64 && reference.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || "._-".unicodeScalars.contains($0)
        }
    }

    public static let maximumSecretLength = 4096

    public static func isValidSecret(_ secret: String) -> Bool {
        !secret.isEmpty && secret.count <= maximumSecretLength
            && !secret.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}

public final class InMemoryPluginCredentialStore: PluginCredentialStore {
    private let lock = NSLock()
    private var secrets: [PluginID: [String: String]] = [:]

    public init() {}

    public func secret(for pluginID: PluginID, reference: String) throws -> String? {
        lock.withLock { secrets[pluginID]?[reference] }
    }

    public func setSecret(_ secret: String, for pluginID: PluginID, reference: String) throws {
        guard PluginCredentialReference.isValid(reference), PluginCredentialReference.isValidSecret(secret) else {
            throw ConfigurationError.invalidAction("The credential cannot be stored")
        }
        lock.withLock { secrets[pluginID, default: [:]][reference] = secret }
    }

    public func removeSecret(for pluginID: PluginID, reference: String) throws {
        _ = lock.withLock { secrets[pluginID]?.removeValue(forKey: reference) }
    }

    public func removeAllSecrets(for pluginID: PluginID) throws {
        _ = lock.withLock { secrets.removeValue(forKey: pluginID) }
    }

    public func secrets(for pluginID: PluginID) throws -> [String: String] {
        lock.withLock { secrets[pluginID] ?? [:] }
    }

    public func pluginIDsWithSecrets() throws -> [PluginID] {
        lock.withLock { secrets.filter { !$0.value.isEmpty }.map(\.key) }
    }
}
