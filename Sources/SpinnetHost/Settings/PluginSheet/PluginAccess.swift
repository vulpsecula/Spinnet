import Foundation
import SpinnetCore

/// One Capability a Plugin asks for, in the words its sheets show: which
/// Commands use it, what exactly it reaches and what stops without it.
struct PluginAccess: Equatable {
    struct Detail: Equatable {
        let label: String
        let lines: [String]
    }

    let capability: PluginCapability
    let title: String
    /// The titles of the Commands that do not work without it. None: optional.
    let needingCommands: [String]
    let needsEveryCommand: Bool
    /// What it reaches in one line, for a sheet that lists nothing else.
    let scope: String?
    let details: [Detail]
    /// Whether the details say more than the title and `scope` do.
    let hasMoreToSay: Bool

    var isOptional: Bool { needingCommands.isEmpty }

    static func all(of manifest: PluginManifest, consentedHosts: [String] = [],
                    appName: (String) -> String? = NativeAppScripts.installedName) -> [PluginAccess] {
        manifest.capabilities.map { PluginAccess($0, of: manifest, consentedHosts: consentedHosts, appName: appName) }
    }

    init(_ capability: PluginCapability, of manifest: PluginManifest, consentedHosts: [String] = [],
         appName: (String) -> String? = NativeAppScripts.installedName) {
        self.capability = capability
        title = capability.localizedTitle
        let needing = manifest.commands.filter { manifest.requiredCapabilities(for: $0).contains(capability) }
        needingCommands = needing.map(\.title)
        needsEveryCommand = needing.count == manifest.commands.count
        let using = manifest.commands.filter {
            needing.map(\.id).contains($0.id) || manifest.optionalCapabilities(forCommand: $0).contains(capability)
        }

        var details: [Detail] = []
        // A Command that reads the selection takes the clipboard only when
        // the App in front has no selection to give.
        let fallback = capability == .readCurrentClipboard
            ? using.filter { manifest.requiredCapabilities(for: $0).contains(.readSelectedText) } : []
        let plain = using.filter { command in !fallback.contains { $0.id == command.id } }.map(\.title)
        let usedBy = fallback.map { localized("\($0.title), when no text is selected") }
            + (plain.isEmpty ? [] : [plain.joined(separator: localized(", "))])
        if !usedBy.isEmpty { details.append(Detail(label: localized("Used by"), lines: usedBy)) }

        let declared = manifest.scope(for: capability)
        var scope: String?
        var exact: [Detail] = []
        switch capability {
        case .contactHTTPS:
            let hosts = declared?.withConsentedHTTPSHosts(consentedHosts).contactableHTTPSHosts ?? consentedHosts
            let lines = Self.grouped(hosts)
            exact.append(Detail(label: localized("Hosts"), lines: lines.isEmpty ? [localized("No host yet")] : lines))
        case .controlExternalApp:
            let apps = declared?.externalApps ?? []
            func name(_ app: PluginCapabilityScope.ExternalAppScope) -> String { appName(app.bundleID) ?? app.displayName }
            if apps.contains(where: \.scripting) {
                exact.append(Detail(label: localized("Apps"), lines: apps.filter(\.scripting).map {
                    localized("\(name($0)): anything \(name($0)) lets scripts do, such as reading and changing its content")
                }))
            }
            // Every link the Plugin may open is listed, so a changed one is seen.
            for app in apps where !app.deepLinkTemplates.isEmpty {
                exact.append(Detail(label: localized("Links to \(name(app))"), lines: app.deepLinkTemplates.map { template in
                    let values = template.parameters.map(\.disclosure).joined(separator: "; ")
                    return values.isEmpty ? template.url : "\(template.url) (\(values))"
                }))
            }
            if apps.count == 1, apps[0].scripting { scope = localized("Anything \(name(apps[0])) lets scripts do") }
            else if !apps.isEmpty { scope = MenuEditorModel.listed(apps.map(name)) }
        case .readClipboardHistory:
            exact.append(Detail(label: localized("Allows"), lines: [capability.localizedExplanation]))
            let types = (declared?.dataTypes ?? []).map(Self.dataType)
            if !types.isEmpty { exact.append(Detail(label: localized("Types"), lines: [types.joined(separator: localized(", "))])) }
        case .readSelectedText, .readCurrentClipboard, .writeClipboard, .insertIntoFocusedApp:
            break // The title says it all.
        case .monitorClipboard, .positionFocusedWindow, .openURL, .openLocalPath, .captureScreen, .readFrontmostApp,
             .quitFrontmostApp, .keepAwake, .readSystemStatus, .navigateFilePanels:
            exact.append(Detail(label: localized("Allows"), lines: [capability.localizedExplanation]))
        case .readReviewedTools, .runReviewedToolTasks:
            exact.append(Detail(label: localized("Allows"), lines: [capability.localizedExplanation]))
            let contacts = capability == .readReviewedTools ? Self.contacts(of: declared?.reviewedTools ?? []) : []
            if !contacts.isEmpty { exact.append(Detail(label: localized("Contacts"), lines: contacts)) }
            scope = "Homebrew" // Not localized: a product name
        }
        if let permission = Self.systemPermission(for: capability) {
            exact.append(Detail(label: localized("Needs"), lines: [localized("\(permission.localizedTitle) in System Settings")]))
        }
        self.details = details + exact

        if scope == nil, using.count < manifest.commands.count, !using.isEmpty {
            scope = MenuEditorModel.listed(using.map(\.title))
        }
        self.scope = scope
        let onlyScripts = capability == .controlExternalApp && declared?.externalApps.count == 1
            && declared?.externalApps[0].deepLinkTemplates.isEmpty == true
        hasMoreToSay = !fallback.isEmpty || (!exact.isEmpty && !onlyScripts)
    }

    /// What it reaches in one line, where the details are not listed.
    var summary: String? {
        guard capability == .contactHTTPS else { return scope }
        return details.first { $0.label == localized("Hosts") }?.lines.joined(separator: localized(", "))
    }

    /// What does not work while the access is off, or will not once the
    /// Plugin is installed without it.
    func consequence(pluginName: String, beforeInstall: Bool = false) -> String? {
        guard !needingCommands.isEmpty else { return nil }
        if needsEveryCommand, needingCommands.count > 1 {
            return beforeInstall ? localized("Every Command of \(pluginName) will be unavailable")
                : localized("Every Command of \(pluginName) is unavailable")
        }
        let commands = MenuEditorModel.listed(needingCommands)
        if beforeInstall { return localized("\(commands) will be unavailable") }
        return needingCommands.count == 1 ? localized("\(commands) is unavailable") : localized("\(commands) are unavailable")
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
