import Foundation
import Security
import SpinnetCore

/// Whether this Host is an Official Build: one built with
/// `SPINNET_OFFICIAL_BUILD`, as `./script/build_and_run.sh --official` and
/// release packaging do. Every other build is a source build, never limited.
enum OfficialBuild {
    #if SPINNET_OFFICIAL_BUILD
    static let isOfficial = true
    #else
    static let isOfficial = false
    #endif

    /// Where Buy opens: the website's pricing, where checkout starts. Keep
    /// this address working for good; shipped builds open it.
    static let purchaseURL: URL? = URL(string: "https://spinnet.vulpsecula.com/#pricing") // Not localized: a URL
}

/// Where an Official Build keeps its Trial start and Activation Code.
protocol ActivationStore: AnyObject {
    func trialStart() -> Date?
    func setTrialStart(_ date: Date)
    func activationCode() -> String?
    func setActivationCode(_ text: String?) throws
}

/// Keeps the Activation Code and Trial start in the user's Keychain, so
/// both survive deleting and reinstalling the app. The Trial start is also
/// kept in UserDefaults, and the earlier of the two counts.
///
/// Both are kept in the item's generic attribute, not its protected data.
/// The release certificate has no Team ID, so the login Keychain ties
/// protected data to the exact build that wrote it, and reading it after a
/// Spinnet Update asks for the login password. Neither value is a secret.
final class KeychainActivationStore: ActivationStore {
    static let service = SpinnetBuildIdentity.current.keychainService("activation") // Not localized: a Keychain service
    private static let trialAccount = "trial-start" // Not localized: a Keychain account
    private static let codeAccount = "activation-code" // Not localized: a Keychain account
    static let trialStartDefaultsKey = "activation.trial-start" // Not localized: a defaults key

    /// The Keychain calls it makes; the system's, except in tests.
    struct Keychain {
        var copy: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemCopyMatching
        var update: (CFDictionary, CFDictionary) -> OSStatus = SecItemUpdate
        var add: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemAdd
        var delete: (CFDictionary) -> OSStatus = SecItemDelete
    }

    private let defaults: UserDefaults
    private let keychain: Keychain

    init(defaults: UserDefaults = .standard, keychain: Keychain = Keychain()) {
        self.defaults = defaults
        self.keychain = keychain
    }

    func trialStart() -> Date? {
        let saved = read(Self.trialAccount).flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
        let mirrored = defaults.object(forKey: Self.trialStartDefaultsKey) as? Date
        return [saved, mirrored].compactMap { $0 }.min()
    }

    func setTrialStart(_ date: Date) {
        defaults.set(date, forKey: Self.trialStartDefaultsKey)
        // The defaults copy is enough if the Keychain refuses.
        try? write(String(date.timeIntervalSince1970), account: Self.trialAccount)
    }

    func activationCode() -> String? { read(Self.codeAccount) }

    func setActivationCode(_ text: String?) throws {
        if let text {
            try write(text, account: Self.codeAccount)
        } else {
            let status = keychain.delete(query(Self.codeAccount) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
        }
    }

    struct KeychainError: Error { let status: OSStatus }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Self.service,
         kSecAttrAccount as String: account]
    }

    private func read(_ account: String) -> String? {
        var query = query(account)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard keychain.copy(query as CFDictionary, &result) == errSecSuccess,
              let data = (result as? [String: Any])?[kSecAttrGeneric as String] as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func write(_ value: String, account: String) throws {
        let item = query(account)
        let data = Data(value.utf8)
        var status = keychain.update(item as CFDictionary, [kSecAttrGeneric as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var added = item
            added[kSecAttrGeneric as String] = data
            added[kSecValueData as String] = Data()
            added[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            added[kSecAttrLabel as String] = "Spinnet activation" // Not localized: the Keychain item label macOS stores
            status = keychain.add(added as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}
