import SpinnetTestSupport
import XCTest

/// A test must leave nothing in the user's Preferences folder.
final class TestDefaultsGuardTests: XCTestCase {
    func testNestedOverridesRestoreLaunchArgumentsWithoutChangingTheSavedPreference() {
        let suite = TestDefaults.suite("Arguments")
        let defaults = TestDefaults.open(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = UUID().uuidString
        defaults.set(false, forKey: key)
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        do {
            let outer = TestDefaults.Arguments(defaults)
            defer { XCTAssertTrue(outer.restore()) }
            outer.set(true, forKey: key)
            XCTAssertTrue(defaults.bool(forKey: key))
            XCTAssertEqual(defaults.persistentDomain(forName: suite)?[key] as? Bool, false)
            let inner = TestDefaults.Arguments(defaults)
            inner.set(false, forKey: key)
            XCTAssertFalse(defaults.bool(forKey: key))
            XCTAssertTrue(inner.restore())
            XCTAssertTrue(defaults.bool(forKey: key))
        }
        XCTAssertFalse(defaults.bool(forKey: key))
        XCTAssertEqual(defaults.volatileDomain(forName: UserDefaults.argumentDomain) as NSDictionary, original as NSDictionary)
    }

    func testASuiteLivesInATemporaryFolderAndNotInTheUsersPreferences() {
        let suite = TestDefaults.suite("Guard")
        let defaults = TestDefaults.open(suite)
        defaults.set("kept", forKey: "value")
        XCTAssertTrue(suite.hasPrefix(FileManager.default.temporaryDirectory.path))
        XCTAssertEqual(TestDefaults.open(suite).string(forKey: "value"), "kept")
        XCTAssertEqual(defaults.persistentDomain(forName: suite)?["value"] as? String, "kept")
        XCTAssertNil(TestDefaults.open().string(forKey: "value"), "Every suite starts empty")
        defaults.removePersistentDomain(forName: suite)
        XCTAssertNil(defaults.string(forKey: "value"))
    }

    func testEveryTestOpensItsSettingsWithTestDefaults() throws {
        let tests = TestRepository.root.appendingPathComponent("Tests", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil))
        var scanned = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            guard !["TestDefaults.swift", "TestDefaultsGuardTests.swift"].contains(file.lastPathComponent) else { continue }
            scanned += 1
            for (index, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines).enumerated()
            where line.contains("UserDefaults(suiteName:") {
                XCTFail("\(file.lastPathComponent):\(index + 1): open a test's settings with TestDefaults.open(_:), "
                    + "which leaves no file in ~/Library/Preferences")
            }
        }
        XCTAssertGreaterThan(scanned, 100)
    }
}
