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
    private var allowsProtectedReads = true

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
                    guard self.allowsProtectedReads else { return errSecAuthFailed }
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

    func testCodeFromAnEarlierVersionIsMovedOnce() {
        let retired: [String: Any] = [kSecValueData as String: Data("SPN1-old".utf8)]
        items[KeychainActivationStore.retiredCodeAccount] = retired
        XCTAssertEqual(store().activationCode(), "SPN1-old")
        XCTAssertEqual(store().activationCode(), "SPN1-old")
        XCTAssertEqual(protectedReads, 1)
        XCTAssertEqual(items[KeychainActivationStore.retiredCodeAccount]?.count, 1, "The earlier item is left alone")
    }

    func testRefusingTheEarlierCodeIsNotAskedAgainAndTheCodeCanBeEntered() throws {
        items[KeychainActivationStore.retiredCodeAccount] = [kSecValueData as String: Data("SPN1-old".utf8)]
        allowsProtectedReads = false
        XCTAssertNil(store().activationCode())
        XCTAssertNil(store().activationCode())
        XCTAssertEqual(protectedReads, 1)
        try store().setActivationCode("SPN1-old")
        XCTAssertEqual(store().activationCode(), "SPN1-old")
        XCTAssertEqual(protectedReads, 1)
    }

    func testTrialFromAnEarlierVersionKeepsItsStartAfterReinstalling() {
        let start = Date(timeIntervalSince1970: 1_000)
        items[KeychainActivationStore.retiredTrialAccount] = [
            kSecValueData as String: Data("1000".utf8), kSecAttrCreationDate as String: start
        ]
        XCTAssertEqual(store().trialStart(), start)
        XCTAssertEqual(protectedReads, 0)
    }
}
