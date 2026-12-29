#if DEBUG
import Foundation
import Security
import SpinnetCore

/// Everything a test build saves outside its app: the launcher's `--test`
/// erases it before each run and `--test --erase` after the last. System
/// Permissions stay, so they are granted once.
struct TestBuildData {
    static let eraseArgument = "--erase-test-data"

    struct Refused: LocalizedError {
        var errorDescription: String? { "Only a test build's saved data can be erased" } // Not localized: launcher terminal output
    }

    let support: URL
    let library: URL
    let defaults: UserDefaults
    var deleteKeychainItem: (CFDictionary) -> OSStatus = SecItemDelete
    var loginItem: LoginItemService = AppBundleLoginItemService()

    func erase(_ identity: SpinnetBuildIdentity, bundleIdentifier: String?) throws {
        guard identity == .test, bundleIdentifier == SpinnetBuildIdentity.test.hostBundleIdentifier else { throw Refused() }
        if [.enabled, .requiresApproval].contains(loginItem.status) { try loginItem.unregister() }
        for service in ["activation", "plugin-credential"] { try eraseKeychain(identity.keychainService(service)) }
        defaults.removePersistentDomain(forName: identity.hostBundleIdentifier)
        let folders = [support.appendingPathComponent(identity.dataFolderName, isDirectory: true)]
            + ["Caches", "HTTPStorages"].map { // Not localized: folder names
                library.appendingPathComponent($0, isDirectory: true)
                    .appendingPathComponent(identity.hostBundleIdentifier, isDirectory: true)
            }
        for folder in folders where FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    private func eraseKeychain(_ service: String) throws {
        let query = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary
        var status = errSecSuccess
        // The login Keychain may delete one matching item at a time.
        for _ in 0..<1000 where status == errSecSuccess { status = deleteKeychainItem(query) }
        guard status == errSecItemNotFound else {
            throw HostCommandError.failed("The test build's Keychain items could not be erased (\(status))") // Not localized: launcher terminal output
        }
    }

    static func eraseIfRequested(arguments: [String]) -> Int32? {
        guard arguments.contains(eraseArgument) else { return nil }
        do {
            let library = try FileManager.default.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            try TestBuildData(support: HostDataDirectory.support, library: library, defaults: .standard)
                .erase(.current, bundleIdentifier: Bundle.main.bundleIdentifier)
            return 0
        } catch {
            FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8)) // Not localized: launcher terminal output
            return 1
        }
    }
}
#endif
