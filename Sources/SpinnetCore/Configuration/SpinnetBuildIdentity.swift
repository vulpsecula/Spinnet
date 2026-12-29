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

    /// What the launcher's `--test` builds: it starts empty and its saved data
    /// is thrown away, so trying Spinnet out never touches a Spinnet in use.
    /// Its own identity, rather than another data folder, is what keeps that
    /// true after Spinnet or macOS reopens it without arguments.
    public static let test = SpinnetBuildIdentity(
        hostBundleIdentifier: "com.vulpsecula.SpinnetHost.test",
        identifierPrefix: "com.vulpsecula.SpinnetHost.test",
        dataFolderName: "Spinnet Test"
    )

    #if SPINNET_TEST_BUILD
    public static let current = test
    #elseif DEBUG
    public static let current = development
    #else
    public static let current = release
    #endif

    /// The bundle identifier 1.0.0-beta.1 and beta.2 shipped with, and every
    /// development build used until the identities were split. The
    /// release and development identities adopt its settings once.
    public static let betaHostBundleIdentifier = "com.vulpsecula.SpinnetHost.preview"
    /// The data folder every build used before the identities were split.
    public static let sharedDataFolderName = "Spinnet"

    /// The login Keychain lets only the app that created an item read it
    /// without asking, and the bundle identifier is part of that identity.
    /// Reading another identity's items would ask for the login password on
    /// every launch.
    public func keychainService(_ name: String) -> String { identifierPrefix + "." + name }
}
