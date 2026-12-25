import Foundation
import SpinnetCore

/// One Capability a Plugin asks for, in the words its lists show: what the
/// Plugin needs it for and exactly what it reaches.
struct PluginAccess: Equatable {
    struct Detail: Equatable {
        let label: String
        let lines: [String]
    }

    let capability: PluginCapability
    /// Names the App when it reaches only one: "Control Bob".
    let title: String
    /// In the author's words, or else which Commands use it.
    let purpose: String
    let details: [Detail]

    /// Everything `manifest` asks for, the most serious first. `addedHosts`
    /// are the ones the user added to the hosts it declares.
    static func all(of manifest: PluginManifest, addedHosts: [String] = [],
                    appName: (String) -> String? = NativeAppScripts.installedName) -> [PluginAccess] {
        PluginCapability.allCases.filter(manifest.capabilities.contains).map {
            PluginAccess($0, of: manifest, addedHosts: addedHosts, appName: appName)
        }
    }

    private init(_ capability: PluginCapability, of manifest: PluginManifest, addedHosts: [String],
                 appName: (String) -> String?) {
        self.capability = capability
        let scope = manifest.scope(for: capability)
        let apps = (scope?.externalApps ?? []).map { (name: appName($0.bundleID) ?? $0.displayName, scope: $0) }
        title = Self.title(of: capability, apps: apps.map(\.name))
        let stated = manifest.capabilityPurposes[capability]
        purpose = stated ?? Self.users(of: capability, in: manifest, all: localized("every Command")).map { localized("Used by \($0)") }
            ?? capability.localizedExplanation

        var details = [Detail(label: localized("Allows"), lines: [capability.localizedExplanation])]
        switch capability {
        case .contactHTTPS:
            let hosts = Self.grouped(manifest.contactableHTTPSHosts(addedHosts: addedHosts))
            details.append(Detail(label: localized("Hosts"), lines: hosts.isEmpty ? [localized("No host yet")] : hosts))
        case .controlExternalApp:
            details.append(Detail(label: apps.count == 1 ? localized("App") : localized("Apps"),
                                  lines: apps.map { "\($0.name) (\($0.scope.bundleID))" }))
        case .openAppLinks:
            // Every link the Plugin may open is listed, so a changed one is seen.
            for app in apps {
                details.append(Detail(label: localized("Links to \(app.name)"), lines: app.scope.deepLinkTemplates.map(Self.link)))
            }
        case .readCurrentClipboard, .readClipboardHistory:
            let types = (scope?.dataTypes ?? []).map(Self.dataType)
            if !types.isEmpty { details.append(Detail(label: localized("Types"), lines: [types.joined(separator: localized(", "))])) }
        case .readReviewedTools:
            let contacts = Self.contacts(of: scope?.reviewedTools ?? [])
            if !contacts.isEmpty { details.append(Detail(label: localized("Contacts"), lines: contacts)) }
        default: break
        }
        if stated != nil, let users = Self.users(of: capability, in: manifest, all: localized("Every Command")) {
            details.append(Detail(label: localized("Used by"), lines: [users]))
        }
        if let permission = Self.systemPermission(for: capability) {
            details.append(Detail(label: localized("Needs"), lines: [localized("\(permission.localizedTitle) in System Settings")]))
        }
        self.details = details
    }

    private static func title(of capability: PluginCapability, apps: [String]) -> String {
        guard apps.count == 1 else { return capability.localizedTitle }
        switch capability {
        case .controlExternalApp: return localized("Control \(apps[0])")
        case .openAppLinks: return localized("Open \(apps[0]) Links")
        default: return capability.localizedTitle
        }
    }

    /// The Commands that use it, or nil when none does. `all` stands for
    /// every one of several.
    private static func users(of capability: PluginCapability, in manifest: PluginManifest, all: String) -> String? {
        let using = manifest.commands.filter { manifest.requiredCapabilities(for: $0).contains(capability) }
        guard !using.isEmpty else { return nil }
        return using.count > 1 && using.count == manifest.commands.count ? all
            : MenuEditorModel.listed(using.map(\.title))
    }

    /// One line for the hosts of each site, in the order they are declared.
    static func grouped(_ hosts: [String]) -> [String] {
        var sites: [(name: String, hosts: [String])] = []
        for host in hosts {
            let name = host.split(separator: ".").suffix(2).joined(separator: ".")
            if let index = sites.firstIndex(where: { $0.name == name }) { sites[index].hosts.append(host) }
            else { sites.append((name, [host])) }
        }
        return sites.map { $0.hosts.joined(separator: localized(", ")) }
    }

    private static func link(_ template: DeepLinkTemplate) -> String {
        let values = template.parameters.map(\.localizedDisclosure).joined(separator: "; ")
        return values.isEmpty ? template.url : "\(template.url) (\(values))"
    }

    /// Where the reads a Plugin declares send something, and what.
    private static func contacts(of tools: [PluginCapabilityScope.ReviewedToolScope]) -> [String] {
        let homebrew = tools.filter { $0.tool == "homebrew" }
        let operations = Set(homebrew.flatMap(\.operations))
        let previews: Set = ["previewInstall", "previewUpgrade", "previewUpgradeAll"]
        var lines: [String] = []
        if operations.contains("vulnerabilities") {
            lines.append(localized("api.osv.dev: source repositories and versions of installed packages"))
        } else if operations.contains("vulnerabilityDetail") {
            lines.append(localized("api.osv.dev: the advisory you open"))
        }
        if operations.contains("packageAnalytics") {
            lines.append(localized("formulae.brew.sh: the package you look at"))
        }
        if homebrew.contains(where: { $0.kinds.contains("formula") && !previews.isDisjoint(with: $0.operations) }) {
            lines.append(localized("ghcr.io: names and versions of the packages in a preview"))
        }
        return lines
    }

    private static func systemPermission(for capability: PluginCapability) -> PluginSystemPermission? {
        switch capability {
        case .readSelectedText, .positionFocusedWindow, .insertIntoFocusedApp, .navigateFilePanels: .accessibility
        case .captureScreen: .screenRecording
        default: nil
        }
    }

    private static func dataType(_ name: String) -> String {
        switch name {
        case "text": localized("Text") // Not localized: a manifest value
        case "url": localized("Links") // Not localized: a manifest value
        case "image": localized("Images") // Not localized: a manifest value
        case "rich_text": localized("Rich text") // Not localized: a manifest value
        case "file_reference": localized("Files") // Not localized: a manifest value
        case "binary": localized("Other data") // Not localized: a manifest value
        default: name
        }
    }
}

extension PluginCapability {
    /// The glyph before its title: what of the user's it reaches.
    var glyph: PhosphorIcon {
        switch self {
        case .readSelectedText, .readCurrentClipboard, .readClipboardHistory, .writeClipboard: .cursorText
        case .captureScreen: .monitor
        case .controlExternalApp, .insertIntoFocusedApp, .quitFrontmostApp, .positionFocusedWindow, .navigateFilePanels,
             .readFrontmostApp: .appWindow
        case .contactHTTPS: .globe
        case .openURL, .openAppLinks, .openLocalPath: .link
        case .readReviewedTools, .runReviewedToolTasks, .readSystemStatus, .keepAwake: .gauge
        }
    }
}
