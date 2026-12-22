import Security
import XCTest
@testable import SpinnetHost

/// Each build has its own code hash, so reading or changing an item another
/// build wrote asks for the login Keychain password. Only attributes are free.
final class KeychainActivationStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "KeychainActivationStoreTests"
    private var items: [String: [String: Any]] = [:]
    private var protectedReads = 0

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func store() -> KeychainActivationStore {
        func account(_ query: CFDictionary) -> String { (query as! [String: Any])[kSecAttrAccount as String] as! String }
        return KeychainActivationStore(defaults: defaults, keychain: .init(
            copy: { query, result in
                guard let item = self.items[account(query)] else { return errSecItemNotFound }
                if (query as! [String: Any])[kSecReturnData as String] as? Bool == true {
                    self.protectedReads += 1
                    result?.pointee = item[kSecValueData as String] as CFTypeRef?
                } else {
                    result?.pointee = item.filter { $0.key != kSecValueData as String } as CFDictionary
                }
                return errSecSuccess
            },
            update: { query, changes in
                guard self.items[account(query)] != nil else { return errSecItemNotFound }
                self.items[account(query)]!.merge(changes as! [String: Any]) { $1 }
                return errSecSuccess
            },
            add: { item, _ in self.items[account(item)] = (item as! [String: Any]); return errSecSuccess },
            delete: { self.items.removeValue(forKey: account($0)) == nil ? errSecItemNotFound : errSecSuccess }
        ))
    }

    func testSavedValuesAreReadWithoutProtectedData() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        store().setTrialStart(start)
        try store().setActivationCode("SPN1-code")
        defaults.removePersistentDomain(forName: suite)
        XCTAssertEqual(store().trialStart(), start)
        XCTAssertEqual(store().activationCode(), "SPN1-code")
        XCTAssertEqual(protectedReads, 0)
    }
}
