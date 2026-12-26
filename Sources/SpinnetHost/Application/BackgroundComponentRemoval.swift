import Foundation
import SpinnetCore

/// Removes the root component that Spinnet 1.0.0-beta.6.1 and earlier
/// installed for Homebrew. Nothing uses it any more, and reinstalling the app
/// leaves it in place, because it lives outside the app.
///
/// `SpinnetBackgroundRemover` does the work and explains how, without a
/// password or anything on screen. A component it cannot reach, such as one
/// whose Login Item the user switched off, is tried again at the next launch.
enum BackgroundComponentRemoval {
    static let label = SpinnetBuildIdentity.current.identifierPrefix + ".privileged-tools"

    /// The programs that offer the removal, by the identity the component
    /// accepts: this Host's, then the one beta.1 and beta.2 shipped with.
    static let offers = ["Offer", "OfferPreview"] // Not localized: program names

    static func start() {
        let programs = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/BackgroundRemoval") // Not localized: a folder in the app
        let definition = "/Library/LaunchDaemons/\(label).plist"
        DispatchQueue.global(qos: .utility).async {
            let removed = run(isInstalled: { FileManager.default.fileExists(atPath: definition) }) { offer in
                let process = Process()
                process.executableURL = programs.appendingPathComponent(offer)
                process.arguments = [label]
                process.standardInput = FileHandle.nullDevice
                try process.run()
                process.waitUntilExit()
            }
            if let removed { HostLog.lifecycle.notice("Retired background component removed: \(removed)") }
        }
    }

    /// Tries each offer until the component is gone. Nil when there was
    /// nothing to remove.
    static func run(isInstalled: () -> Bool, offer: (String) throws -> Void) -> Bool? {
        guard isInstalled() else { return nil }
        for name in offers {
            try? offer(name)
            if !isInstalled() { return true }
        }
        return false
    }
}
