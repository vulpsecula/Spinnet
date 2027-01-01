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

    /// For Host code that reads the process defaults directly. Restore in defer or tearDown.
    public struct Arguments {
        private let defaults: UserDefaults
        private let original: [String: Any]

        public init(_ defaults: UserDefaults = .standard) {
            self.defaults = defaults
            original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        }

        public func set(_ value: Bool, forKey key: String) {
            var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            arguments[key] = value
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        }

        @discardableResult
        public func restore() -> Bool {
            // Removing the argument domain leaves overrides in place on macOS.
            defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain)
            return defaults.volatileDomain(forName: UserDefaults.argumentDomain) as NSDictionary == original as NSDictionary
        }
    }
}
