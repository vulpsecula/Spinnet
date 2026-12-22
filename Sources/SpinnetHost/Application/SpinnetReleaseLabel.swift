import Foundation
import SpinnetCore

/// The version a packaged build is released as: the Host version, with a
/// suffix such as -beta.3 for a pre-release.
enum SpinnetReleaseLabel {
    static let betaChannel = "beta" // Not localized: a feed channel

    static func current(in bundle: Bundle = .main) -> String {
        bundle.object(forInfoDictionaryKey: "SpinnetReleaseLabel") as? String ?? HostVersion.currentString // Not localized: an Info.plist key
    }

    /// The number updates are compared by; nil in an unpackaged build.
    static func build(in bundle: Bundle = .main) -> String? {
        guard bundle.object(forInfoDictionaryKey: "SpinnetReleaseLabel") != nil else { return nil } // Not localized: an Info.plist key
        return bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String // Not localized: an Info.plist key
    }

    static func isPreRelease(_ label: String) -> Bool { label.contains("-") }
}
