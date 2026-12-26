import Foundation
import SpinnetCore

enum SpinnetReleaseLabel {
    static let betaChannel = "beta" // Not localized: a feed channel

    static func current(in bundle: Bundle = .main) -> String {
        bundle.object(forInfoDictionaryKey: "SpinnetReleaseLabel") as? String ?? HostVersion.currentString // Not localized: an Info.plist key
    }

    static func build(in bundle: Bundle = .main) -> String? {
        guard bundle.object(forInfoDictionaryKey: "SpinnetReleaseLabel") != nil else { return nil } // Not localized: an Info.plist key
        return bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String // Not localized: an Info.plist key
    }

    static func isPreRelease(_ label: String) -> Bool { label.contains("-") }
}
