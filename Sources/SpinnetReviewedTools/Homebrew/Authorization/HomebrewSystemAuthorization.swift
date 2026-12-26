import SpinnetCore
import Foundation
import CryptoKit
import Security

/// The signing identities the Host, the Task runner and the password helper
/// check in one another before a Homebrew Task or its password prompt starts.
public enum HomebrewSystemAuthorization {
    private static let identifierPrefix = SpinnetBuildIdentity.current.identifierPrefix
    public static let runnerIdentifier = identifierPrefix + ".task-runner"
    public static let hostIdentifier = SpinnetBuildIdentity.current.hostBundleIdentifier

    /// The stable identity that signed this build. Apple-issued identities are
    /// matched by team; Spinnet's self-signed release identity has no team, so
    /// its exact leaf certificate is pinned instead. Ad-hoc builds have neither.
    public enum Signer: Equatable, Sendable {
        case team(String)
        case certificate(sha1: String)
    }

    package static func signer(team: String?, leafCertificate: Data?) -> Signer? {
        if let team, !team.isEmpty { return .team(team) }
        guard let leafCertificate, !leafCertificate.isEmpty else { return nil }
        return .certificate(sha1: Insecure.SHA1.hash(data: leafCertificate).map { String(format: "%02X", $0) }.joined())
    }

    /// Requires peers signed by this build's own stable identity. Ad-hoc builds cannot start Tasks that need one.
    public static func requirement(identifier: String) throws -> String {
        guard let signer = currentSigner else { throw unstableSigner }
        return try requirement(identifier: identifier, signer: signer)
    }

    /// Read once: a process's signer never changes.
    private static let currentSigner: Signer? = {
        var code: SecCode?, staticCode: SecStaticCode?, information: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let dictionary = information as? [String: Any] else { return nil }
        let leaf = (dictionary[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first.map { SecCertificateCopyData($0) as Data }
        return signer(team: dictionary[kSecCodeInfoTeamIdentifier as String] as? String, leafCertificate: leaf)
    }()

    package static func requirement(identifier: String, signer: Signer) throws -> String {
        switch signer {
        case .team(let team):
            guard team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil else { throw unstableSigner }
            return "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
        case .certificate(let hash):
            guard hash.range(of: "^[0-9A-Fa-f]{40}$", options: .regularExpression) != nil else { throw unstableSigner }
            return "identifier \"\(identifier)\" and certificate leaf = H\"\(hash)\""
        }
    }

    private static var unstableSigner: PluginHostServiceError {
        .unavailable("System authorization requires a stable signed Spinnet build")
    }

    public static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}
