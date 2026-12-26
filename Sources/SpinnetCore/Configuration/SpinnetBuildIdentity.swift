import Foundation

public struct SpinnetBuildIdentity: Equatable, Sendable {
    public let hostBundleIdentifier: String
    public let identifierPrefix: String
    public let dataFolderName: String
    public static let release = SpinnetBuildIdentity(
        hostBundleIdentifier: "com.vulpsecula.SpinnetHost",
        identifierPrefix: "com.vulpsecula.SpinnetHost",
        dataFolderName: "Spinnet"
    )

    public static let development = SpinnetBuildIdentity(
        hostBundleIdentifier: "com.vulpsecula.SpinnetHost.dev",
        identifierPrefix: "com.vulpsecula.SpinnetHost.dev",
        dataFolderName: "Spinnet Dev"
    )

    #if DEBUG
    public static let current = development
    #else
    public static let current = release
    #endif

    /// The bundle identifier 1.0.0-beta.1 and beta.2 shipped with, and every
    /// development build used until the identities were split. Both
    /// identities adopt its settings once.
    public static let betaHostBundleIdentifier = "com.vulpsecula.SpinnetHost.preview"
    /// The data folder every build used before the identities were split.
    public static let sharedDataFolderName = "Spinnet"

    /// The login Keychain lets only the app that created an item read it
    /// without asking, and the bundle identifier is part of that identity.
    /// Reading another identity's items would ask for the login password on
    /// every launch.
    public func keychainService(_ name: String) -> String { identifierPrefix + "." + name }
}
