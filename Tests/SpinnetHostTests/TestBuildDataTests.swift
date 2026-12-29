#if DEBUG
import Security
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

final class TestBuildDataTests: XCTestCase {
    private final class LoginItem: LoginItemService {
        var status = LoginItemStatus.enabled
        func register() throws { status = .enabled }
        func unregister() throws { status = .notRegistered }
        func openSystemSettingsLoginItems() {}
    }

    private var root: URL!
    private let files = FileManager.default
    private let loginItem = LoginItem()
    private var keychain = ["com.vulpsecula.SpinnetHost.test.activation": 2,
                            "com.vulpsecula.SpinnetHost.test.plugin-credential": 1,
                            "com.vulpsecula.SpinnetHost.dev.plugin-credential": 1]
    private var folders: [String] {
        ["Support/Spinnet", "Support/Spinnet Dev", "Support/Spinnet Test"]
            + ["Caches", "HTTPStorages"].flatMap { folder in
                ["", ".dev", ".test"].map { "\(folder)/com.vulpsecula.SpinnetHost\($0)" }
            }
    }

    override func setUpWithError() throws {
        root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        for folder in folders {
            try files.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws { try files.removeItem(at: root) }

    private func data() -> TestBuildData {
        TestBuildData(support: root.appendingPathComponent("Support"), library: root, defaults: TestDefaults.open(),
                      deleteKeychainItem: { [unowned self] query in
                          let service = (query as NSDictionary)[kSecAttrService as String] as? String ?? ""
                          guard let count = keychain[service], count > 0 else { return errSecItemNotFound }
                          keychain[service] = count - 1
                          return errSecSuccess
                      }, loginItem: loginItem)
    }

    private func remaining() -> [String] {
        folders.filter { files.fileExists(atPath: root.appendingPathComponent($0).path) }
    }

    func testErasingRemovesOnlyWhatTheTestBuildSaved() throws {
        try data().erase(.test, bundleIdentifier: SpinnetBuildIdentity.test.hostBundleIdentifier)
        XCTAssertEqual(remaining(), folders.filter { !$0.lowercased().hasSuffix("test") })
        XCTAssertEqual(keychain.filter { $0.value > 0 }.map(\.key), ["com.vulpsecula.SpinnetHost.dev.plugin-credential"])
        XCTAssertEqual(loginItem.status, .notRegistered)
        XCTAssertNoThrow(try data().erase(.test, bundleIdentifier: SpinnetBuildIdentity.test.hostBundleIdentifier),
                         "Nothing left to erase is not a failure")
    }

    func testNoOtherBuildErasesAnything() {
        let test = SpinnetBuildIdentity.test
        for (identity, bundle) in [(SpinnetBuildIdentity.development, test.hostBundleIdentifier),
                                   (.release, SpinnetBuildIdentity.release.hostBundleIdentifier),
                                   (test, SpinnetBuildIdentity.development.hostBundleIdentifier)] {
            XCTAssertThrowsError(try data().erase(identity, bundleIdentifier: bundle))
        }
        XCTAssertThrowsError(try data().erase(test, bundleIdentifier: nil))
        XCTAssertEqual(remaining(), folders)
        XCTAssertEqual(keychain.values.reduce(0, +), 4)
        XCTAssertEqual(loginItem.status, .enabled)
    }
}
#endif
