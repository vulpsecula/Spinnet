import Foundation
import SpinnetCore

/// What of the user's a Capability reaches, as Privacy & Permissions groups
/// it.
enum PluginReachGroup: CaseIterable {
    case selection, screen, apps, network, links, mac

    init(_ capability: PluginCapability) {
        switch capability {
        case .readSelectedText, .readCurrentClipboard, .readClipboardHistory, .monitorClipboard, .writeClipboard: self = .selection
        case .captureScreen: self = .screen
        case .controlExternalApp, .positionFocusedWindow, .readFrontmostApp, .quitFrontmostApp, .insertIntoFocusedApp, .navigateFilePanels: self = .apps
        case .contactHTTPS: self = .network
        case .openURL, .openLocalPath: self = .links
        case .readReviewedTools, .runReviewedToolTasks, .readSystemStatus, .keepAwake: self = .mac
        }
    }

    var title: String {
        switch self {
        case .selection: localized("What you select and copy")
        case .screen: localized("The screen")
        case .apps: localized("Other Apps and windows")
        case .network: localized("The network")
        case .links: localized("Links and files")
        case .mac: localized("This Mac")
        }
    }

    var icon: PhosphorIcon {
        switch self {
        case .selection: .cursorText
        case .screen: .monitor
        case .apps: .appWindow
        case .network: .globe
        case .links: .link
        case .mac: .gauge
        }
    }
}

/// What one Plugin reaches in one group, and the switch for it.
struct PluginReach: Equatable {
    let pluginID: PluginID
    let name: String
    /// Its decisions on every Capability it declares in the group.
    let grants: [PluginCapabilityGrant]
    var consentedHosts: [String] = []

    /// It asks for something the user has not decided on yet.
    var isPending: Bool { grants.contains { $0.decision == .notDetermined } }
    var isOn: Bool { !isPending && grants.contains { $0.decision == .granted } }

    /// The Capabilities the switch decides when it is flipped: what is still
    /// asked for, else everything in the group.
    var switched: [PluginCapability] {
        (isPending ? grants.filter { $0.decision == .notDetermined } : grants).map(\.capability)
    }

    /// "Selected text, writes to the clipboard": what it reaches now, or what
    /// it would when it is off.
    func detail(appName: (String) -> String? = NativeAppScripts.installedName) -> String {
        let reached = isOn ? grants.filter { $0.decision == .granted } : grants
        return PluginReach.phrase(reached, consentedHosts: consentedHosts, appName: appName)
    }

    static func phrase(_ grants: [PluginCapabilityGrant], consentedHosts: [String] = [],
                       appName: (String) -> String? = NativeAppScripts.installedName) -> String {
        let capabilities = Set(grants.map(\.capability))
        func has(_ wanted: PluginCapability...) -> Bool { capabilities.isSuperset(of: wanted) }
        var parts: [String] = []
        if has(.readSelectedText, .readCurrentClipboard) { parts.append(localized("Selected text and clipboard")) }
        else if has(.readSelectedText) { parts.append(localized("Selected text")) }
        else if has(.readCurrentClipboard) { parts.append(localized("The clipboard")) }
        if has(.readClipboardHistory) { parts.append(localized("Entries in Clipboard History")) }
        if has(.monitorClipboard) { parts.append(localized("Follows what you copy")) }
        if has(.writeClipboard) { parts.append(localized("Writes to the clipboard")) }
        if has(.captureScreen) { parts.append(localized("Captures the screen")) }
        if has(.controlExternalApp) {
            let apps = grants.first { $0.capability == .controlExternalApp }?.scope?.externalApps
                .map { appName($0.bundleID) ?? $0.displayName } ?? []
            parts.append(apps.isEmpty ? localized("Controls other Apps") : localized("Controls \(MenuEditorModel.listed(apps))"))
        }
        if has(.readFrontmostApp, .quitFrontmostApp) { parts.append(localized("Sees and quits the App in front")) }
        else if has(.readFrontmostApp) { parts.append(localized("Sees the App in front")) }
        else if has(.quitFrontmostApp) { parts.append(localized("Quits the App in front")) }
        if has(.positionFocusedWindow) { parts.append(localized("Moves and resizes windows")) }
        if has(.navigateFilePanels) { parts.append(localized("Chooses the folder in Open and Save panels")) }
        if has(.insertIntoFocusedApp) { parts.append(localized("Types into the App in front")) }
        if has(.contactHTTPS) {
            let declared = grants.first { $0.capability == .contactHTTPS }?.scope?.httpsHosts ?? []
            parts.append(hosts(declared + consentedHosts.filter { !declared.contains($0) }))
        }
        if has(.openURL, .openLocalPath) { parts.append(localized("Opens links, files and folders")) }
        else if has(.openURL) { parts.append(localized("Opens links")) }
        else if has(.openLocalPath) { parts.append(localized("Opens files and folders")) }
        if has(.readReviewedTools) { parts.append(localized("Reads installed packages")) }
        if has(.runReviewedToolTasks) { parts.append(localized("Asks to run Homebrew Tasks")) }
        if has(.readSystemStatus) { parts.append(localized("Reads system status")) }
        if has(.keepAwake) { parts.append(localized("Keeps the Mac awake")) }
        return parts.enumerated().map { index, part in index == 0 ? part : part.prefix(1).lowercased() + part.dropFirst() }
            .joined(separator: localized(", "))
    }

    private static func hosts(_ hosts: [String]) -> String {
        switch hosts.count {
        case 0: localized("No host yet")
        case 1, 2: MenuEditorModel.listed(hosts)
        default: localized("\(hosts[0]) and \(hosts.count - 1) more hosts")
        }
    }

    /// The group's line: "Bob, Clipboard History and 3 more".
    static func line(_ plugins: [PluginReach]) -> (text: String, asks: Bool) {
        let asking = plugins.filter(\.isPending).map(\.name)
        switch asking.count {
        case 0: break
        case 1: return (localized("\(asking[0]) asks for more access"), true)
        default: return (localized("\(asking.count) Plugins ask for more access"), true)
        }
        let on = plugins.filter(\.isOn).map(\.name)
        switch on.count {
        case 0: return (localized("No Plugin"), false)
        case 1, 2: return (MenuEditorModel.listed(on), false)
        default: return (localized("\(on[0]), \(on[1]) and \(on.count - 2) more"), false)
        }
    }
}

extension PrivacyPermissionsModel {
    /// The groups the Plugins reach, each with its Plugins in name order.
    func pluginReach(of manifests: [PluginManifest]) -> [(group: PluginReachGroup, plugins: [PluginReach])] {
        var groups: [PluginReachGroup: [PluginReach]] = [:]
        for manifest in manifests.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
            for (group, grants) in Dictionary(grouping: capabilityGrants(for: manifest), by: { PluginReachGroup($0.capability) }) {
                groups[group, default: []].append(PluginReach(
                    pluginID: manifest.id, name: manifest.name, grants: grants,
                    consentedHosts: group == .network ? consentedHTTPSHosts(for: manifest) : []))
            }
        }
        return PluginReachGroup.allCases.compactMap { group in groups[group].map { (group, $0) } }
    }

    /// One Plugin's switch in one group.
    func setReach(_ reach: PluginReach, on: Bool, version: String) {
        for capability in on ? reach.switched : reach.grants.map(\.capability) {
            setCapabilityDecision(on ? .granted : .denied, for: reach.pluginID, pluginVersion: version, capability: capability)
        }
    }
}
