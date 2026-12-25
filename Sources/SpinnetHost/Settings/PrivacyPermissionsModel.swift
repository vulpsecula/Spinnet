import ApplicationServices
import Combine
import CoreGraphics
import Foundation
import SpinnetCore
import SpinnetReviewedTools
import ServiceManagement

/// Owns the authority Settings presents: the Host's System Permissions and
/// Background Operations, what the user agreed to for each Plugin and the
/// hosts they added, and the sheets about one Plugin.
///
/// Authority decides what a Menu Item can do, so every change here has to reach
/// the Menu Editor: a lost System Permission or a Plugin that lacks the user's
/// agreement turns Actions unavailable. `onAuthorityChanged` is that signal,
/// and it fires for permission refreshes and for every change of agreement.
final class PrivacyPermissionsModel: ObservableObject {
    @Published private(set) var accessibilityPermissionGranted: Bool
    @Published private(set) var screenRecordingPermissionGranted: Bool
    /// The user asked for Screen Recording during this run and it still reads
    /// as missing. macOS applies the grant only to a relaunched process: the
    /// user turns Spinnet on in System Settings and chooses its Quit & Reopen,
    /// and a restart stays on offer for when they chose Later.
    @Published private(set) var screenRecordingAwaitsRestart = false
    /// Whether this Host can reopen itself, and how it does.
    var canRelaunch = HostRelaunch.isAvailable
    var relaunch: () -> Void = HostRelaunch.relaunch
    @Published private(set) var backgroundOperationsStatus: HostBackgroundOperationsStatus
    @Published private(set) var backgroundOperationsError: String?
    /// True while an Enable request waits, possibly for macOS's administrator dialog.
    @Published private(set) var backgroundOperationsEnabling = false

    /// The Plugin whose Plugin Settings sheet is open.
    @Published var pluginSettingsManifest: PluginManifest?
    /// An installed Plugin that waits for the user's agreement, while the
    /// sheet that lists what it asks for is open.
    @Published private(set) var pluginAwaitingAgreement: PluginManifest?

    /// Fires whenever authority changes in a way that can alter Menu Item
    /// availability.
    var onAuthorityChanged: (() -> Void)?
    /// Host-rendered connection setup, shared by Library and Menu Item sheets.
    var connectionSettings: ((PluginID) -> ExternalAppConnectionsModel)?
    /// Records that the user agreed to everything an installed Plugin declares.
    var agreeToPlugin: ((PluginManifest) throws -> Void)?
    /// Says that the agreement could not be saved, and why.
    var onAgreementFailed: ((PluginManifest, Error) -> Void)?
    /// Saves the hosts a user adds or takes back before that takes effect.
    /// The writer uses its argument and must not read back from grantStore.
    var persistPluginConsents: ([PluginConsent]) throws -> Void = { _ in }
    var onEndpointConsentSaved: (() -> Void)?

    private enum Keys {
        static let screenRecordingRequested = "privacy.screen-recording-requested"
        static let accessibilityRequested = "privacy.accessibility-requested"
    }

    /// The settings that record what macOS was asked. macOS keys System
    /// Permissions by bundle identifier, so they describe only the app that
    /// asked and never move to another identity.
    static let systemPermissionRequestKeys: Set<String> = [Keys.screenRecordingRequested, Keys.accessibilityRequested]

    private let grantStore: PluginCapabilityGrantStore
    private let manifests: () -> [PluginManifest]
    private let accessibilityPermissionCheck: () -> Bool
    private let accessibilityPermissionRequest: () -> Void
    private let defaults: UserDefaults
    private var grantObserver: UUID?
    private let screenRecordingPermissionCheck: () -> Bool
    private let screenRecordingPermissionRequest: () -> Bool
    private let backgroundOperationsCheck: () -> HostBackgroundOperationsStatus
    private let backgroundOperationsRequest: (@escaping (HostBackgroundOperationsStatus) -> Void) -> Void
    private let backgroundOperationsEnable: () throws -> Void
    private let openBackgroundOperationsSettings: () -> Void
    private let enablesBackgroundOperationsAsynchronously: Bool
    private lazy var backgroundStatusRefresh = BackgroundStatusRefresh<HostBackgroundOperationsStatus>(
        request: backgroundOperationsRequest,
        apply: { [weak self] status in
            guard let self else { return }
            if status == .enabled && self.backgroundOperationsError != nil { self.backgroundOperationsError = nil }
            guard status != self.backgroundOperationsStatus else { return }
            self.backgroundOperationsStatus = status
            self.onAuthorityChanged?()
        }
    )

    init(
        grantStore: PluginCapabilityGrantStore,
        manifests: @escaping () -> [PluginManifest],
        accessibilityPermissionCheck: @escaping () -> Bool,
        accessibilityPermissionRequest: @escaping () -> Void = {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        },
        defaults: UserDefaults,
        screenRecordingPermissionCheck: @escaping () -> Bool = { CGPreflightScreenCaptureAccess() },
        screenRecordingPermissionRequest: @escaping () -> Bool = { CGRequestScreenCaptureAccess() },
        backgroundOperationsCheck: @escaping () -> HostBackgroundOperationsStatus = HostBackgroundOperationsStatus.current,
        backgroundOperationsRequest: ((@escaping (HostBackgroundOperationsStatus) -> Void) -> Void)? = nil,
        backgroundOperationsEnable: @escaping () throws -> Void = HomebrewSystemAuthorization.prepareService,
        openBackgroundOperationsSettings: @escaping () -> Void = { SMAppService.openSystemSettingsLoginItems() },
        enablesBackgroundOperationsAsynchronously: Bool = false
    ) {
        self.enablesBackgroundOperationsAsynchronously = enablesBackgroundOperationsAsynchronously
        self.backgroundOperationsCheck = backgroundOperationsCheck
        self.backgroundOperationsRequest = backgroundOperationsRequest ?? { completion in completion(backgroundOperationsCheck()) }
        self.backgroundOperationsEnable = backgroundOperationsEnable
        self.openBackgroundOperationsSettings = openBackgroundOperationsSettings
        backgroundOperationsStatus = backgroundOperationsCheck()
        self.screenRecordingPermissionCheck = screenRecordingPermissionCheck
        self.screenRecordingPermissionRequest = screenRecordingPermissionRequest
        screenRecordingPermissionGranted = screenRecordingPermissionCheck()
        self.grantStore = grantStore
        self.manifests = manifests
        self.accessibilityPermissionCheck = accessibilityPermissionCheck
        self.accessibilityPermissionRequest = accessibilityPermissionRequest
        self.defaults = defaults
        accessibilityPermissionGranted = accessibilityPermissionCheck()

        // Installing, removing and clearing change what a Plugin may do, some
        // of them off the main thread, which is where views are told.
        grantObserver = grantStore.observeChanges { [weak self] in
            let refresh = { [weak self] in
                self?.objectWillChange.send()
                self?.onAuthorityChanged?()
            }
            if Thread.isMainThread { refresh() } else { DispatchQueue.main.async(execute: refresh) }
        }
    }

    deinit {
        if let grantObserver { grantStore.removeChangeObserver(grantObserver) }
    }

    // MARK: System Permissions

    /// Reads the background component without waiting in the App activation
    /// callback. Production supplies the worker request; direct model callers
    /// retain their injected synchronous check unless they supply one too.
    func refreshBackgroundOperationsStatusAsynchronously() {
        backgroundStatusRefresh.refresh()
    }

    /// Reads the System Permissions again and signals `onAuthorityChanged`
    /// only when one of them changed. The background component's status is
    /// a synchronous query to macOS that only the Privacy & Permissions page
    /// shows, so a page that does not show it can skip it.
    func refreshSystemPermissionStatus(includingBackgroundOperations: Bool = true) {
        let before = (accessibilityPermissionGranted, screenRecordingPermissionGranted, backgroundOperationsStatus)
        // This runs on every activation: values that did not change are not
        // set again, so the open window is not redrawn for nothing.
        let accessibility = accessibilityPermissionCheck()
        if accessibility != accessibilityPermissionGranted { accessibilityPermissionGranted = accessibility }
        let screenRecording = screenRecordingPermissionCheck()
        if screenRecording != screenRecordingPermissionGranted { screenRecordingPermissionGranted = screenRecording }
        if screenRecordingPermissionGranted && screenRecordingAwaitsRestart { screenRecordingAwaitsRestart = false }
        if includingBackgroundOperations {
            backgroundStatusRefresh.invalidate()
            let status = backgroundOperationsCheck()
            if status != backgroundOperationsStatus { backgroundOperationsStatus = status }
            if backgroundOperationsStatus == .enabled && backgroundOperationsError != nil { backgroundOperationsError = nil }
        }
        if before != (accessibilityPermissionGranted, screenRecordingPermissionGranted, backgroundOperationsStatus) {
            onAuthorityChanged?()
        }
    }

    /// Only an explicit action enables background work. Initialization, focus
    /// changes and permission refreshes never register a service or open Settings.
    func manageBackgroundOperations() {
        backgroundStatusRefresh.invalidate()
        backgroundOperationsError = nil
        // Preserve the action the user actually clicked. A stale "Open Settings"
        // or "Check Again" button must never become an enable request.
        switch backgroundOperationsStatus {
        case .notEnabled:
            // Another window may already have registered or approved Spinnet.
            switch backgroundOperationsCheck() {
            case .notEnabled:
                enableBackgroundOperations()
                return
            case .approvalRequired: openBackgroundOperationsSettings()
            case .enabled, .unavailable: break
            }
        case .approvalRequired, .enabled:
            openBackgroundOperationsSettings()
        case .unavailable: break
        }
        finishBackgroundOperationsAction()
    }

    /// Installing asks macOS for an administrator. Production waits for that
    /// off the main thread so Settings keeps drawing behind the dialog.
    private func enableBackgroundOperations() {
        guard !backgroundOperationsEnabling else { return }
        let enable = backgroundOperationsEnable
        let finish: (Error?) -> Void = { [weak self] error in
            guard let self else { return }
            self.backgroundOperationsEnabling = false
            if let error { self.backgroundOperationsError = error.localizedDescription }
            self.finishBackgroundOperationsAction()
        }
        guard enablesBackgroundOperationsAsynchronously else {
            do { try enable(); finish(nil) } catch { finish(error) }
            return
        }
        backgroundOperationsEnabling = true
        let focus = HostFocusReturn.capture()
        DispatchQueue.global(qos: .userInitiated).async {
            let failure: Error?
            do { try enable(); failure = nil } catch { failure = error }
            DispatchQueue.main.async {
                finish(failure)
                focus.restore()
            }
        }
    }

    private func finishBackgroundOperationsAction() {
        refreshSystemPermissionStatus()
        // Waiting for macOS approval is a normal setup state, not a Task error.
        if backgroundOperationsStatus == .approvalRequired { backgroundOperationsError = nil }
    }

    func isGranted(_ permission: PluginSystemPermission) -> Bool {
        switch permission {
        case .accessibility: return accessibilityPermissionGranted
        case .screenRecording: return screenRecordingPermissionGranted
        }
    }

    /// Shows the macOS Screen Recording prompt. This is the only place Spinnet
    /// asks, and only a button the user presses calls it; launching,
    /// installing a Plugin, or refreshing status only preflights.
    ///
    /// macOS shows the prompt once and then expects the user to use System
    /// Settings, so after the first request this returns false and the caller
    /// opens System Settings too. Every request still asks macOS, which lists
    /// Spinnet in System Settings: a first request macOS filed under another
    /// app, as it can right after Spinnet replaced a beta at the same path
    /// until the user logs out, is repaired by the next. A new grant may take
    /// effect only after Spinnet relaunches.
    @discardableResult
    func requestScreenRecordingPermission() -> Bool {
        let prompted = !defaults.bool(forKey: Keys.screenRecordingRequested)
        defaults.set(true, forKey: Keys.screenRecordingRequested)
        _ = screenRecordingPermissionRequest()
        refreshSystemPermissionStatus()
        screenRecordingAwaitsRestart = !screenRecordingPermissionGranted
        return prompted
    }

    /// Asks macOS once, which also lists Spinnet under Accessibility so the
    /// user only has to switch it on. Spinnet never asks at launch: the guide
    /// explains the permission first, and this runs from its button.
    /// Returns false once macOS has been asked, so the button opens Settings.
    func requestAccessibilityPermission() -> Bool {
        guard !defaults.bool(forKey: Keys.accessibilityRequested) else { return false }
        defaults.set(true, forKey: Keys.accessibilityRequested)
        accessibilityPermissionRequest()
        refreshSystemPermissionStatus()
        return true
    }

    // MARK: What needs a permission

    /// What cannot work without it, as its row says; nil when nothing the
    /// user has needs it. The mouse trigger is always on.
    func need(for permission: PluginSystemPermission) -> String? {
        if permission == .accessibility { return localized("The mouse trigger needs it") }
        return Self.need(of: manifests().filter { manifest in
            manifest.commands.contains { manifest.requiredSystemPermissions(for: $0).contains(permission) }
        })
    }

    var backgroundOperationsNeed: String? {
        Self.need(of: manifests().filter { manifest in
            manifest.commands.contains { manifest.declares(.runReviewedToolTasks, for: $0.id) }
        })
    }

    private static func need(of plugins: [PluginManifest]) -> String? {
        let names = plugins.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        switch names.count {
        case 0: return nil
        case 1: return localized("\(names[0]) needs it")
        case 2: return localized("\(names[0]) and \(names[1]) need it")
        default: return localized("\(names[0]) and \(names.count - 1) more need it")
        }
    }

    // MARK: What the user agreed to

    /// What an installed Plugin declares that the user has not agreed to. All
    /// its Actions are unavailable until they do.
    func missingAccess(of manifest: PluginManifest) -> [PluginCapability] {
        grantStore.missing(in: manifest)
    }

    /// Lists what the Plugin asks for, as installing it does, with Allow.
    func reviewAccess(of pluginID: PluginID) {
        pluginAwaitingAgreement = manifests().first { $0.id == pluginID && !missingAccess(of: $0).isEmpty }
    }

    func agree() {
        guard let manifest = pluginAwaitingAgreement else { return }
        pluginAwaitingAgreement = nil
        do { try agreeToPlugin?(manifest) } catch { onAgreementFailed?(manifest, error) }
    }

    func cancelAgreement() {
        guard pluginAwaitingAgreement != nil else { return }
        pluginAwaitingAgreement = nil
    }

    // MARK: Hosts the user added

    /// Hosts the user added to this Plugin's contact scope.
    func addedHTTPSHosts(for manifest: PluginManifest) -> [String] {
        grantStore.addedHTTPSHosts(for: manifest)
    }

    /// What a Configuration Sheet must disclose before saving these inputs.
    func endpointConsent(for manifest: PluginManifest, inputs: [CommandID: JSONValue]) -> HTTPSEndpointConsent {
        HTTPSEndpointConsent(manifest: manifest, inputs: inputs, grantStore: grantStore)
    }

    /// What Plugin Settings must disclose before saving these values.
    func endpointConsent(for manifest: PluginManifest, settings: [String: JSONValue]) -> HTTPSEndpointConsent {
        HTTPSEndpointConsent(manifest: manifest, settings: settings, grantStore: grantStore)
    }

    /// Records the user's consent to new endpoint hosts, or refuses the save.
    func approveEndpointConsent(_ consent: HTTPSEndpointConsent, allowedHosts: Set<String>) throws {
        try consent.commit(allowedHosts: allowedHosts, grantStore: grantStore, persisting: persistPluginConsents)
        if !consent.newHosts.isEmpty { onEndpointConsentSaved?() }
    }

    /// Adds back hosts the user had added before.
    func addHTTPSHosts(_ hosts: [String], for manifest: PluginManifest) throws {
        try grantStore.addHTTPSHosts(hosts, for: manifest, persisting: persistPluginConsents)
        onEndpointConsentSaved?()
    }

    /// Takes back hosts the user added. The Plugin's running work stops.
    func removeAddedHTTPSHosts(_ hosts: [String], for manifest: PluginManifest) throws {
        try grantStore.removeAddedHTTPSHosts(hosts, for: manifest.id, persisting: persistPluginConsents)
        onEndpointConsentSaved?()
    }

    // MARK: Plugin Settings

    /// Opens the Plugin Settings sheet.
    func showPluginSettings(_ pluginID: PluginID) {
        pluginSettingsManifest = manifests().first { $0.id == pluginID }
    }
}

// MARK: System Permission presentation

extension PrivacyPermissionsModel {
    /// The live status line for a System Permission, as the Welcome Guide's
    /// permission step shows it.
    func statusTitle(for permission: PluginSystemPermission) -> String {
        if isGranted(permission) { return localized("\(permission.localizedTitle) granted") }
        if permission == .screenRecording && screenRecordingAwaitsRestart {
            return localized("Turn on Spinnet in System Settings, then choose Quit & Reopen")
        }
        return localized("\(permission.localizedTitle) required")
    }

    /// Screen Recording is requested from the user's first click; after that,
    /// and for every other permission, the button opens System Settings.
    func actionTitle(for permission: PluginSystemPermission) -> String {
        return permission == .screenRecording && !isGranted(permission) && !screenRecordingAwaitsRestart
            ? localized("Enable Screen Recording")
            : localized("Open \(permission.localizedTitle) Settings")
    }

    /// What the permission's button does: ask macOS once (Screen Recording,
    /// Accessibility), or open the System Settings pane.
    func performAction(for permission: PluginSystemPermission, openURL: (URL) -> Bool) {
        if permission == .screenRecording, !isGranted(permission), requestScreenRecordingPermission() { return }
        if permission == .accessibility, !isGranted(permission), requestAccessibilityPermission() { return }
        if let url = permission.systemSettingsURL { _ = openURL(url) }
    }

    /// System Settings' Quit & Reopen applies a new Screen Recording grant;
    /// a restart is offered beside it for a user who chose Later.
    func offersRestart(for permission: PluginSystemPermission) -> Bool {
        permission == .screenRecording && screenRecordingAwaitsRestart && canRelaunch
    }

    func restart() {
        guard canRelaunch else { return }
        relaunch()
    }
}

extension PluginSystemPermission {
    /// The System Settings pane where the user grants this permission.
    var systemSettingsURL: URL? {
        switch self {
        case .accessibility:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .screenRecording:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        }
    }
}
