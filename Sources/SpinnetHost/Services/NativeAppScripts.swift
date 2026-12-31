import AppKit
import Carbon
import SpinnetCore
import SpinnetWindowing

enum NativeAppScripts {
    static let services = AppScriptServices(prepare: { id, launches, _, check in
        try prepare(id, launches, check)
    }, frontApp: {
        NSWorkspace.shared.frontmostApplication.map { "\($0.processIdentifier)" }
    }, run: run, missingApp: { localized("Install \($0) to use \($0) Commands") })

    static func installed(_ bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.resolvingSymlinksInPath()
    }

    static func running(_ bundleID: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier?.lowercased() == bundleID.lowercased() && !$0.isTerminated
        }
    }

    static func permission(_ bundleID: String, prompt: Bool) -> OSStatus {
        let actualID = installed(bundleID).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? bundleID
        let target = NSAppleEventDescriptor(bundleIdentifier: actualID)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard,
                                                    prompt && !HostScreenPresence.isRunningTests)
    }

    /// Whether the user told macOS not to let Spinnet control the App. macOS
    /// knows only while the App runs.
    static func permissionDenied(_ bundleID: String) -> Bool {
        running(bundleID) && permission(bundleID, prompt: false) == OSStatus(-1743)
    }

    static func installedName(_ bundleID: String) -> String? { installed(bundleID).map(name) }

    private static func name(_ url: URL) -> String {
        Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String // Not localized: an Info.plist key
            ?? Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleName") as? String // Not localized: an Info.plist key
            ?? url.deletingPathExtension().lastPathComponent
    }

    struct Native {
        var installed: (String) -> URL? = NativeAppScripts.installed
        var running: (String) -> Bool = NativeAppScripts.running
        var permission: (String, Bool) -> OSStatus = NativeAppScripts.permission
        var launch: (URL) -> Void = { url in
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
        }
        var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        var wait: () -> Void = { Thread.sleep(forTimeInterval: 0.05) }
    }

    static func prepare(_ bundleID: String, _ launches: Bool,
                        _ check: () throws -> Void, native: Native = .init()) throws -> Bool {
        var changed = false
        guard let url = native.installed(bundleID) else { throw PluginHostServiceError.externalAppMissing(bundleID) }
        try check()
        if launches && !native.running(bundleID) {
            native.launch(url)
            let deadline = native.now() + 10
            while !native.running(bundleID), native.now() < deadline {
                try check()
                native.wait()
            }
            changed = true
        }
        try check()
        guard native.running(bundleID) else { return changed }
        var status = native.permission(bundleID, false)
        if status == -1744 {
            try check()
            status = native.permission(bundleID, true)
            changed = true
        }
        try check()
        switch status {
        case noErr, -600: return changed
        case -1743: throw PluginHostServiceError.automationPermissionDenied(name(url))
        default: throw PluginHostServiceError.failed(localized("Automation permission could not be checked. Try connecting again."))
        }
    }

    static func checkedTarget(_ bundleID: String, native: Native = .init()) throws -> URL {
        guard let url = native.installed(bundleID) else { throw PluginHostServiceError.externalAppMissing(bundleID) }
        guard native.running(bundleID) else { throw PluginHostServiceError.appScriptAvailability(.notRunning) }
        switch native.permission(bundleID, false) {
        case noErr: return url
        case -600: throw PluginHostServiceError.appScriptAvailability(.notRunning)
        case -1744: throw PluginHostServiceError.appScriptAvailability(.permissionNeeded)
        case -1743: throw PluginHostServiceError.automationPermissionDenied(name(url))
        default: throw PluginHostServiceError.failed(localized("Automation permission could not be checked. Try connecting again."))
        }
    }

    private static func run(_ call: AppScriptCall, _ source: String, _ control: ActionExecutionControl) throws -> JSONValue {
        let bundleID = call.script.bundleID
        let url = try checkedTarget(bundleID)
        try control.check()
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/SpinnetAppScriptRunner") // Not localized: a helper path
        let executable = FileManager.default.isExecutableFile(atPath: helper.path) ? helper
            : Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("SpinnetAppScriptRunner") // Not localized: a helper name
        return try AppScriptRunnerProcess.run(executable: executable,
            header: .init(bundleID: Bundle(url: url)?.bundleIdentifier ?? bundleID, appPath: url.path),
            request: .init(source: source, handler: call.handler, arguments: call.arguments), control: control)
    }
}
