import Foundation

/// Saved settings for a test. macOS keeps a file in the user's
/// `~/Library/Preferences` for every suite name ever written, even once its
/// domain is removed, so a test suite is a path in a temporary folder that
/// goes away when the run ends. `TestDefaultsGuardTests` fails on any other
/// suite.
public enum TestDefaults {
    private static let directory: URL = {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetTestDefaults-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        atexit { try? FileManager.default.removeItem(at: TestDefaults.directory) }
        return directory
    }()

    /// A new, empty suite's name, which is also its domain's.
    public static func suite(_ label: String = "suite") -> String {
        directory.appendingPathComponent("\(label).\(UUID().uuidString)").path
    }

    public static func open(_ suite: String = TestDefaults.suite()) -> UserDefaults {
        precondition(suite.hasPrefix(directory.path + "/"), "Name the suite with TestDefaults.suite(_:)")
        return UserDefaults(suiteName: suite)!
    }
}
