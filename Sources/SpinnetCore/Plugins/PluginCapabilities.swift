import Foundation

/// What a Plugin may ask for, one protected thing the Host does for it at a
/// time. The cases are in the order the user reads them: what can change or
/// destroy their work first, then what sees it, what leaves the Mac or opens
/// something, and what is visible or minor.
public enum PluginCapability: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    /// Anything one named App lets scripts do. Never an App that runs
    /// whatever it is told to (`RefusedApps`).
    case controlExternalApp = "control_external_app"
    /// Typing text into the App in front in place of its selection. Separate
    /// from `write_clipboard`: inserting changes a document, copying does not.
    case insertIntoFocusedApp = "insert_into_focused_app"

    case readClipboardHistory = "read_clipboard_history"
    case readSelectedText = "read_selected_text"
    case readCurrentClipboard = "read_current_clipboard"

    case contactHTTPS = "contact_https"
    case openURL = "open_url"
    /// The declared Deep Link Templates of a named App. Separate from
    /// controlling it: a link is fixed, listed for the user, and answers with
    /// nothing.
    case openAppLinks = "open_app_links"
    case openLocalPath = "open_local_path"

    case runReviewedToolTasks = "run_reviewed_tool_tasks"
    /// Asking the Host to close the front window of, quit or force quit the
    /// App in front, or one an App Target names: Close and Quit exactly as
    /// the App's own ⌘W and ⌘Q do; Force Quit, and a close or quit of an App
    /// not in front, after a Host Confirmation. It tells the Plugin nothing
    /// about the App.
    case quitFrontmostApp = "quit_frontmost_app"
    case captureScreen = "capture_screen"
    case writeClipboard = "write_clipboard"
    case positionFocusedWindow = "position_focused_window"
    /// Takes the Open or Save panel in front to a folder.
    case navigateFilePanels = "navigate_file_panels"
    /// Identifying the App in front, by its name, bundle identifier and an
    /// App Target. Separate from quitting it.
    case readFrontmostApp = "read_frontmost_app"
    case readReviewedTools = "read_reviewed_tools"
    case readSystemStatus = "read_system_status"
    /// Host-owned prevention of idle system and display sleep.
    case keepAwake = "keep_awake"

    /// Marked for the user: it can change or destroy their work, in Apps that
    /// Spinnet knows nothing about.
    public var isHighRisk: Bool { self == .controlExternalApp || self == .insertIntoFocusedApp }

    public var title: String {
        switch self {
        case .controlExternalApp: return "Control External Apps"
        case .insertIntoFocusedApp: return "Insert Text into the Current App"
        case .readClipboardHistory: return "Read Clipboard History"
        case .readSelectedText: return "Read Selected Text"
        case .readCurrentClipboard: return "Read Current Clipboard"
        case .contactHTTPS: return "Exchange Data with Websites"
        case .openURL: return "Open Links"
        case .openAppLinks: return "Open External App Links"
        case .openLocalPath: return "Open Files, Folders and Apps"
        case .runReviewedToolTasks: return "Manage Homebrew Packages and Services"
        case .quitFrontmostApp: return "Close Windows and Quit Apps"
        case .captureScreen: return "Capture the Screen"
        case .writeClipboard: return "Write to the Clipboard"
        case .positionFocusedWindow: return "Move and Resize the Focused Window"
        case .navigateFilePanels: return "Choose the Folder in Open and Save Panels"
        case .readFrontmostApp: return "Identify the Current App"
        case .readReviewedTools: return "Read Homebrew Packages and Services"
        case .readSystemStatus: return "Read System Status"
        case .keepAwake: return "Keep the Mac Awake"
        }
    }

    /// What it covers, whichever Plugin asks for it.
    public var explanation: String {
        switch self {
        case .controlExternalApp: return "Do anything the App lets scripts do, such as reading, changing and deleting its content."
        case .insertIntoFocusedApp: return "Replace the selection in the Current App with text the Plugin supplies."
        case .readClipboardHistory: return "Read what Clipboard History keeps, including what it kept before you installed the Plugin."
        case .readSelectedText: return "Read the text selected in the Current App. When the App does not share it, Spinnet copies it and then puts your clipboard back."
        case .readCurrentClipboard: return "Read what is on the clipboard when you use the Plugin."
        case .contactHTTPS: return "Send data to these websites and read what they answer."
        case .openURL: return "Open http and https links in a browser. The browser, not the Plugin, loads the page."
        case .openAppLinks: return "Open these links. The App decides what each one does."
        case .openLocalPath: return "Open files and folders in Finder or another App, and open Apps. The App that opens a file can read it; the Plugin receives nothing from it."
        case .runReviewedToolTasks: return "Install, upgrade and remove packages, and start and stop services, after you confirm it. Updating Homebrew itself needs no confirmation. A Task goes on after the view closes and keeps the Mac awake; stopping it does not undo what it already changed."
        case .quitFrontmostApp: return "Ask Spinnet to close the front window of, quit or force quit the App in front, or one the Plugin identified. Close and Quit are the App's own ⌘W and ⌘Q, so it may ask you to save first, and only Apps whose menus offer them can be closed or quit that way. Spinnet names the App and asks you before a force quit, or before closing or quitting an App that is not in front; it never closes or quits Spinnet or parts of macOS."
        case .captureScreen: return "Take a screenshot of an area, the full screen or a window, then copy it or save it to a folder you chose. The Plugin never receives the image."
        case .writeClipboard: return "Replace what is on the clipboard with text."
        case .positionFocusedWindow: return "Read the focused window's frame and its screen, move or resize that window, and move it into or out of full screen."
        case .navigateFilePanels: return "Take the Open or Save panel in front, in any App, to a folder. Spinnet never opens, saves or chooses a file there, and the Plugin learns only whether such a panel was in front."
        case .readFrontmostApp: return "Read the name and bundle identifier of the App in front of Spinnet, and which ways Spinnet would close or quit it. Never a list of your Apps."
        case .readReviewedTools: return "Read Homebrew packages, taps, services, brew doctor results, and installed Apps that Homebrew can adopt. Reading data never installs or upgrades packages or changes trusted sources."
        case .readSystemStatus: return "Read aggregate CPU use, memory use, startup disk capacity and internal battery status. No process names, paths or history."
        case .keepAwake: return "Keep the Mac and its display from sleeping while idle. Choosing Sleep, closing the lid and a low battery still put it to sleep. Stop it from the Spinnet Status Item at any time."
        }
    }
}

/// System authority that may be required in addition to a user-granted
/// Plugin Capability.
public enum PluginSystemPermission: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case accessibility
    case screenRecording = "screen_recording"

    public var title: String {
        switch self {
        case .accessibility:
            return "Accessibility"
        case .screenRecording:
            return "Screen Recording"
        }
    }

    public var explanation: String {
        switch self {
        case .accessibility:
            return "Lets Spinnet intercept the configured Side Button, see the chosen trackpad tap, read selected text, send keyboard actions such as Paste or Cut, move the focused window, and close or quit an App through its own menu for the Plugins you installed."
        case .screenRecording:
            return "Lets Spinnet take screenshots, for its own Capture commands and for Plugins that capture the screen. Spinnet asks for it only when you choose Enable Screen Recording."
        }
    }
}

/// A narrow operation exposed by the Host to a Plugin helper.
public enum PluginHostService: String, Codable, CaseIterable, Equatable, Hashable {
    case readClipboardHistoryContent = "read_clipboard_history_content"
    case readSelectedText = "read_selected_text"
    case writeClipboard = "write_clipboard"
    case readCurrentClipboard = "read_current_clipboard"
    case readClipboardHistory = "read_clipboard_history"
    /// Opens the Clipboard History window, the one Host Surface (ADR 0002).
    /// The user reads their own history there and the Plugin learns nothing,
    /// so it needs no Capability.
    case presentClipboardHistory = "present_clipboard_history"
    /// The focused window's frame and its screen's visible frame, and nothing
    /// else from the accessibility tree.
    case readFocusedWindow = "read_focused_window"
    /// Moves and resizes whichever window is focused when the request arrives.
    /// The Plugin supplies bounds, never a window or an accessibility action.
    case setFocusedWindowFrame = "set_focused_window_frame"
    /// Moves whichever window is focused into or out of macOS full screen.
    /// Full screen is not a frame, so it is not a `set_focused_window_frame`
    /// input; the Plugin supplies nothing and learns nothing.
    case toggleFocusedWindowFullScreen = "toggle_focused_window_full_screen"
    case goToFolderInFilePanel = "go_to_folder_in_file_panel"
    /// Returns the focused window to the frame it had before Spinnet last
    /// moved it. The Host remembers that frame; the Plugin supplies nothing.
    case restoreFocusedWindowFrame = "restore_focused_window_frame"
    /// Hands one validated http or https link to a browser. The
    /// Plugin learns nothing back, so opening a page is not fetching it.
    case openURL = "open_url"
    /// Starts one native screen capture with the options the Plugin names,
    /// saving only to a folder configured on its Action. The Host captures,
    /// copies and saves; the Plugin learns nothing about the image.
    case captureScreen = "capture_screen"
    /// One HTTPS request to a host in the Plugin's consented contact scope.
    /// The Host owns the transport, redirects, and Credential Uses.
    case httpsRequest = "https_request"
    /// Invokes one declared App Script handler.
    case runAppScript = "run_app_script"
    /// Opens one of the Plugin's Deep Link Templates, filled in with bounded
    /// values, in the application that handles its scheme, without bringing
    /// it forward.
    case openDeepLink = "open_deep_link"
    case openLocalPath = "open_local_path"
    /// Replaces the focused App's selection with the supplied text.
    case insertText = "insert_text"
    /// The BCP 47 code of text the Plugin supplies, decided on this Mac. The
    /// Plugin already holds the text and nothing leaves the machine, so it
    /// needs no Capability.
    case detectLanguage = "detect_language"
    /// Plugin Storage (ADR 0015): the value the Plugin keeps under a key, or
    /// null. Each Plugin reaches only its own store, and keeps there only
    /// what it already held, so none of these needs a Capability.
    case getStorageValue = "get_storage_value"
    /// Keeps a JSON value under a key, within the Plugin Storage limits.
    case setStorageValue = "set_storage_value"
    case removeStorageValue = "remove_storage_value"
    /// The names of the Plugin's keys, without their values.
    case listStorageKeys = "list_storage_keys"
    case clearStorage = "clear_storage"
    /// The `apps.frontmost` (#83), which has no separate internal adapter
    /// name: the App in front and its App Target.
    case identifyFrontmostApp = "apps.frontmost"
    case systemMetrics = "system.metrics"
    case showReviewedServices = "tools.showServices"
    case reviewedToolRead = "tools.read"
    case keepAwakeEffect = "system.keepAwake"
    case listActivities = "activities.list"
    case stopActivity = "activities.stop"

    /// Raw execution names that are not public catalogue IDs.
    public var usesInternalName: Bool { !rawValue.contains(".") }

    /// The Plugin Storage services, answered by `PluginStorage`.
    public var isPluginStorage: Bool {
        [.getStorageValue, .setStorageValue, .removeStorageValue, .listStorageKeys, .clearStorage].contains(self)
    }

    /// The Capability the user must have agreed to for a Plugin to request
    /// the service, or nil when the service gives it nothing it does not
    /// already hold.
    public var requiredCapability: PluginCapability? {
        switch self {
        case .readSelectedText:
            return .readSelectedText
        case .readCurrentClipboard: return .readCurrentClipboard
        case .readClipboardHistory, .readClipboardHistoryContent:
            return .readClipboardHistory
        case .writeClipboard:
            return .writeClipboard
        case .readFocusedWindow, .setFocusedWindowFrame, .toggleFocusedWindowFullScreen, .restoreFocusedWindowFrame:
            return .positionFocusedWindow
        case .goToFolderInFilePanel: return .navigateFilePanels
        case .openURL:
            return .openURL
        case .openLocalPath: return .openLocalPath
        case .captureScreen:
            return .captureScreen
        case .httpsRequest:
            return .contactHTTPS
        case .runAppScript:
            return .controlExternalApp
        case .openDeepLink:
            return .openAppLinks
        case .insertText:
            return .insertIntoFocusedApp
        case .systemMetrics: return .readSystemStatus
        case .showReviewedServices, .reviewedToolRead: return .readReviewedTools
        case .keepAwakeEffect: return .keepAwake
        case .listActivities, .stopActivity: return nil
        case .identifyFrontmostApp:
            return .readFrontmostApp
        case .presentClipboardHistory, .detectLanguage, .getStorageValue, .setStorageValue, .removeStorageValue,
             .listStorageKeys, .clearStorage:
            return nil
        }
    }

    public var requiredSystemPermission: PluginSystemPermission? {
        switch self {
        case .readSelectedText, .readFocusedWindow, .setFocusedWindowFrame, .toggleFocusedWindowFullScreen, .restoreFocusedWindowFrame,
             .goToFolderInFilePanel:
            return .accessibility
        case .writeClipboard, .readCurrentClipboard, .readClipboardHistory,
             .readClipboardHistoryContent, .presentClipboardHistory:
            return nil
        case .openURL, .openLocalPath:
            return nil
        case .captureScreen:
            return .screenRecording
        case .httpsRequest:
            return nil
        case .runAppScript, .openDeepLink:
            return nil
        case .insertText:
            return .accessibility
        case .identifyFrontmostApp, .keepAwakeEffect, .listActivities, .stopActivity, .reviewedToolRead, .systemMetrics, .showReviewedServices:
            return nil
        case .detectLanguage, .getStorageValue, .setStorageValue, .removeStorageValue, .listStorageKeys, .clearStorage:
            return nil
        }
    }
}

public enum PluginHostServiceError: Error, Equatable, CustomStringConvertible, LocalizedError {
    case capabilityDenied(PluginCapability)
    /// The request exceeds the declared scope, regardless of the grant decision.
    /// It has the same wire category as a denied grant, but is never recoverable.
    case capabilityScopeDenied(PluginCapability)
    case systemPermissionDenied(PluginSystemPermission)
    /// macOS refused Spinnet's Apple Events to the named application.
    case automationPermissionDenied(String)
    case externalAppMissing(String)
    case externalAppOperationUnsupported(String)
    case invalidInput(String)
    case unavailable(String)
    case failed(String)
    /// A Plugin Storage write over a limit. It stored nothing, and unlike
    /// every other failure the script may catch it and carry on.
    case storageLimitExceeded(String)
    /// An insertion under `host_operations` refused or
    /// failed because of its target.
    case insertion(InsertionFailure)
    case tool(ReviewedToolFailure)
    /// Native reviewed-read failure detail, already bounded and sanitized.
    case toolReadFailed(String)
    case appScriptAvailability(AppScriptAvailabilityFailure)
    case appScriptFailed(number: Int, message: String)

    public var description: String {
        switch self {
        case .capabilityDenied(let capability):
            return "Capability \(capability.rawValue) is not granted"
        case .capabilityScopeDenied(let capability):
            return "The request is outside the scope of Capability \(capability.rawValue)"
        case .systemPermissionDenied(let permission):
            return "System Permission \(permission.rawValue) is not granted"
        case .automationPermissionDenied(let application):
            return "Allow Spinnet to control \(application) in System Settings > Privacy & Security > Automation, then try again"
        case .externalAppMissing(let message):
            return message
        case .externalAppOperationUnsupported(let message):
            return message
        case .invalidInput(let message):
            return "Host Service input is invalid: \(message)"
        case .unavailable(let message):
            return "Host Service is unavailable: \(message)"
        case .failed(let message):
            return "Host Service failed: \(message)"
        case .storageLimitExceeded(let message):
            return message
        case .appScriptFailed(_, let message): return message
        case .appScriptAvailability(let failure): return failure.message
        case .tool(let failure): return failure.message
        case .toolReadFailed(let message): return message
        case .insertion(let failure):
            return failure.message
        }
    }

    public var errorDescription: String? { description }

    public var runtimeFailureCategory: PluginRuntimeFailureCategory {
        switch self {
        case .capabilityDenied, .capabilityScopeDenied:
            return .capabilityDenied
        case .systemPermissionDenied:
            return .systemPermissionDenied
        case .automationPermissionDenied:
            return .automationPermissionDenied
        case .externalAppMissing:
            return .externalAppMissing
        case .externalAppOperationUnsupported:
            return .externalAppOperationUnsupported
        case .invalidInput, .unavailable, .failed:
            return .hostServiceFailed
        case .storageLimitExceeded:
            return .storageLimitExceeded
        case .appScriptFailed: return .appScriptFailed
        case .appScriptAvailability(let failure): return PluginRuntimeFailureCategory(rawValue: failure.rawValue)!
        case .tool(let failure): return PluginRuntimeFailureCategory(rawValue: failure.rawValue)!
        case .toolReadFailed: return .toolFailed
        case .insertion(let failure):
            return failure.reason == .targetChanged ? .insertionTargetChanged : .hostServiceFailed
        }
    }

    public var actionFailureCategory: ActionFailureCategory {
        switch self {
        case .capabilityDenied, .capabilityScopeDenied:
            return .capabilityDenied
        case .systemPermissionDenied:
            return .systemPermissionDenied
        case .automationPermissionDenied:
            return .automationPermissionDenied
        case .externalAppMissing:
            return .externalAppMissing
        case .externalAppOperationUnsupported:
            return .externalAppOperationUnsupported
        case .invalidInput, .unavailable, .failed, .storageLimitExceeded:
            return .hostServiceFailed
        case .tool, .toolReadFailed, .appScriptAvailability, .appScriptFailed: return .hostServiceFailed
        case .insertion(let failure):
            return failure.reason == .targetChanged ? .insertionTargetChanged : .hostServiceFailed
        }
    }
}

public enum ExternalAppBudgets {
    /// Maximum user text the Host copies into one External App request.
    /// Structured JSON and AppleScript string encoding add bounded overhead.
    public static let maximumRequestTextBytes = 512 * 1024
}

/// The Host-side seam used to broker a validated Plugin request. The package
/// supplies the connection-bound Plugin identity; a helper request does not.
public protocol PluginHostServiceBroker {
    func execute(
        request: PluginRuntimeHostServiceRequest,
        for package: PluginPackage,
        action: ActionConfiguration
    ) throws -> JSONValue
}

/// Broker for public Host Services. Every request checks the
/// current manifest declaration, what the user agreed to, and the current
/// System Permission before touching a protected Host provider.
public final class CapabilityCheckedHostServiceBroker: PluginHostServiceBroker {
    private let grantStore: PluginCapabilityGrantStore
    private let systemPermissionCheck: (PluginSystemPermission) -> Bool
    private let clipboard: HostClipboardServices
    private let windows: HostWindowServices
    private let workspace: HostWorkspaceServices
    private let screenCapture: HostScreenCaptureServices
    private let text: HostTextServices
    private let network: HostNetworkServices
    private let externalApps: HostExternalAppServices
    private let tools: HostReviewedToolServices
    private let pluginStorage: PluginStorage?
    private let keepAwakeEffects: HostKeepAwake?
    private let activities: HostActivities?
    private let pluginRegistry: PluginRegistry?
    private var managementInvalidationObserver: UUID?
    private var managementRevocationObserver: UUID?
    let systemMetrics = SystemMetricsSampler()

    public var responseCache: FetchedResponseCache { network.responseCache }

    public init(grantStore: PluginCapabilityGrantStore,
                systemPermissionCheck: @escaping (PluginSystemPermission) -> Bool,
                clipboard: HostClipboardServices = .init(), windows: HostWindowServices = .init(),
                workspace: HostWorkspaceServices = .init(), screenCapture: HostScreenCaptureServices = .init(),
                text: HostTextServices = .init(), network: HostNetworkServices = .init(),
                externalApps: HostExternalAppServices = .init(), tools: HostReviewedToolServices = .init(),
                pluginStorage: PluginStorage? = nil, keepAwakeEffects: HostKeepAwake? = nil,
                activities: HostActivities? = nil, pluginRegistry: PluginRegistry? = nil) {
        self.grantStore = grantStore
        self.systemPermissionCheck = systemPermissionCheck
        self.clipboard = clipboard; self.windows = windows; self.workspace = workspace
        self.screenCapture = screenCapture; self.text = text; self.network = network
        self.externalApps = externalApps; self.tools = tools; self.pluginStorage = pluginStorage
        self.keepAwakeEffects = keepAwakeEffects; self.activities = activities; self.pluginRegistry = pluginRegistry
        managementInvalidationObserver = pluginRegistry?.observeInvalidation { tools.invalidateManagementTargets(owner: $0) }
        managementRevocationObserver = grantStore.observeRevocation { tools.invalidateManagementTargets(owner: $0) }
    }

    deinit {
        if let token = managementInvalidationObserver { pluginRegistry?.removeInvalidationObserver(token) }
        if let token = managementRevocationObserver { grantStore.removeRevocationObserver(token) }
    }

    /// Checks what a request for `service` needs before anything is touched:
    /// that the Action is the Plugin's own, that the Command declares the
    /// Capability and the user agreed to it, and that macOS grants the System
    /// Permission. A Plugin View's standard actions are checked the same way.
    public func authorize(_ service: PluginHostService, for package: PluginPackage,
                          action: ActionConfiguration) throws {
        try authorize(service.requiredCapability.map { [$0] } ?? [], permission: service.requiredSystemPermission,
                      for: package, action: action)
    }

    /// The same check for an operation of the catalogue that no direct
    /// Host Service adapter performs, such as `apps.quit`: the Capabilities and
    /// System Permission the catalogue gives it.
    public func authorize(_ operation: HostServiceDefinition, for package: PluginPackage,
                          action: ActionConfiguration) throws {
        try authorize(operation.capabilities, permission: operation.systemPermission?.checked, for: package, action: action)
    }

    private func authorize(_ capabilities: [PluginCapability], permission: PluginSystemPermission?,
                           for package: PluginPackage, action: ActionConfiguration) throws {
        if package.manifest.externalAppConnections.contains(where: { $0.commandIDs.contains(action.commandID) }) {
            guard let pluginRegistry,
                  let owner = pluginRegistry.ownerAdmission(for: package.manifest.id),
                  pluginRegistry.isCurrent(owner, for: package),
                  pluginRegistry.availability(for: action).isAvailable else {
                throw PluginHostServiceError.unavailable("Connect the External App in Plugin Settings before using this Command")
            }
        }
        let isPluginsOwnAction = package.manifest.id == action.pluginID
            && package.manifest.commands.contains(where: { $0.matchesExecutableDefinition(action.declaredCommand) })
        for capability in capabilities {
            guard isPluginsOwnAction, grantStore.allows(capability, for: action.commandID, in: package.manifest) else {
                throw PluginHostServiceError.capabilityDenied(capability)
            }
        }
        if capabilities.isEmpty, !isPluginsOwnAction {
            throw PluginHostServiceError.failed("The Action is not one of this Plugin's Commands")
        }

        if let permission, !systemPermissionCheck(permission) {
            throw PluginHostServiceError.systemPermissionDenied(permission)
        }
    }

    public func execute(
        request: PluginRuntimeHostServiceRequest,
        for package: PluginPackage,
        action: ActionConfiguration
    ) throws -> JSONValue {
        try execute(request: request, for: package, action: action, storageGeneration: nil)
    }

    func storageGeneration(for pluginID: PluginID) -> UInt64? {
        pluginStorage?.generation(for: pluginID)
    }

    func execute(request: PluginRuntimeHostServiceRequest, for package: PluginPackage,
                 action: ActionConfiguration, storageGeneration: UInt64?, control: ActionExecutionControl? = nil) throws -> JSONValue {
        let admission = request.service == .keepAwakeEffect ? keepAwakeAdmission(for: package) : nil
        return try execute(request: request, for: package, action: action, effectAdmission: admission,
                           storageGeneration: storageGeneration, control: control)
    }

    public func prepareAppScripts(for package: PluginPackage, action: ActionConfiguration,
                                  control: ActionExecutionControl) throws -> AppScriptPreparation {
        let scripts = package.manifest.scripts(for: action.commandID)
        guard !scripts.isEmpty else { return AppScriptPreparation() }
        guard package.manifest.id == action.pluginID,
              package.manifest.commands.contains(where: { $0.matchesExecutableDefinition(action.declaredCommand) }),
              let registry = pluginRegistry, let owner = registry.ownerAdmission(for: package.manifest.id),
              registry.isCurrent(owner, for: package) else {
            throw PluginHostServiceError.unavailable("App Script owner is unavailable")
        }
        let invalidation = registry.observeInvalidation { id in
            if id == package.manifest.id { control.stop(.helperTerminated) }
        }
        let revocation = grantStore.observeRevocation { id in
            if id == package.manifest.id { control.stop(.helperTerminated) }
        }
        let front = externalApps.appScripts.frontApp()
        let cleanup = {
            registry.removeInvalidationObserver(invalidation)
            self.grantStore.removeRevocationObserver(revocation)
        }
        func check() throws {
            try control.checkCancellation()
            guard registry.isCurrent(owner, for: package) else {
                throw PluginHostServiceError.unavailable("App Script owner is unavailable")
            }
            guard grantStore.allows(.controlExternalApp, for: action.commandID, in: package.manifest) else {
                throw PluginHostServiceError.capabilityDenied(.controlExternalApp)
            }
        }
        do {
            var changed = false
            var prepared = Set<String>()
            for script in scripts where prepared.insert(script.bundleID).inserted {
                try check()
                let touched = try namingMissingApp(script.bundleID, in: package.manifest) {
                    try externalApps.appScripts.prepare(script.bundleID, script.launchesApp, control, check)
                }
                changed = changed || touched
            }
            try check()
            return AppScriptPreparation(validate: {
                try check()
                if changed, self.externalApps.appScripts.frontApp() != front {
                    throw PluginHostServiceError.failed("The Current App changed. Run the Action again.")
                }
            }, finish: cleanup)
        } catch {
            cleanup()
            throw error
        }
    }

    /// An App that is not installed can only be named by the manifest.
    private func namingMissingApp<Value>(_ bundleID: String, in manifest: PluginManifest, _ body: () throws -> Value) throws -> Value {
        do {
            return try body()
        } catch PluginHostServiceError.externalAppMissing {
            let app = manifest.scope(for: .controlExternalApp)?.externalApps.first { $0.bundleID == bundleID }
            throw PluginHostServiceError.externalAppMissing(externalApps.appScripts.missingApp(app?.displayName ?? bundleID))
        }
    }

    /// Captures ownership before dispatch; no manifest/version equality can
    /// turn an old registration or revoked authority into a current one.
    public func keepAwakeAdmission(for package: PluginPackage) -> KeepAwakeAdmission? {
        guard let effect = keepAwakeEffects?.ownerAdmission(for: package.manifest.id),
              let registry = pluginRegistry, let registration = registry.ownerAdmission(for: package.manifest.id),
              registry.isCurrent(registration, for: package) else { return nil }
        return KeepAwakeAdmission(registration: registration, effect: effect)
    }

    public func execute(request: PluginRuntimeHostServiceRequest, for package: PluginPackage,
                        action: ActionConfiguration, admittedOwner: KeepAwakeAdmission) throws -> JSONValue {
        guard request.service == .keepAwakeEffect else {
            throw PluginHostServiceError.invalidInput("Effect admission applies only to system.keepAwake")
        }
        return try execute(request: request, for: package, action: action, effectAdmission: admittedOwner,
                           storageGeneration: nil)
    }

    private func execute(request: PluginRuntimeHostServiceRequest, for package: PluginPackage,
                         action: ActionConfiguration, effectAdmission: KeepAwakeAdmission?,
                         storageGeneration: UInt64?, control: ActionExecutionControl? = nil) throws -> JSONValue {
        let service = request.service
        if service == .keepAwakeEffect, let registry = pluginRegistry {
            guard let effectAdmission, registry.isCurrent(effectAdmission.registration, for: package),
                  keepAwakeEffects?.isCurrent(effectAdmission.effect) == true else {
                throw PluginHostServiceError.unavailable("The accepted effect owner is no longer current")
            }
        }
        // What a request may name is set by the manifest, so an invalid one
        // fails as that, whatever the user agreed to.
        switch service {
        case .showReviewedServices:
            try ReviewedServicesAddition.validate(request.input)
            try ReviewedServicesAddition.authorize(in: package.manifest.scope(for: .readReviewedTools))
        case .systemMetrics:
            _ = try SystemMetricsInput(request.input)
        case .reviewedToolRead:
            try HomebrewAutoremove.check(request.input, service: ReviewedToolReads.id, manifest: package.manifest)
            try HomebrewCommandOutput.check(request.input, manifest: package.manifest)
            try HomebrewReadInput(request.input).authorize(in: package.manifest.scope(for: .readReviewedTools))
        case .httpsRequest:
            try network.validate(request.input, for: package, grantStore: grantStore)
        case .runAppScript:
            _ = try AppScriptCall(request.input, manifest: package.manifest, commandID: action.commandID)
        case .openDeepLink:
            _ = try externalApps.deepLink(from: request.input, scope: package.manifest.scope(for: .openAppLinks))
        default: break
        }
        try authorize(service, for: package, action: action)

        switch service {
        case .showReviewedServices:
            try tools.present(package, action: action, input: request.input); return .null
        case .systemMetrics:
            return try systemMetrics.read(request.input, owner: package.manifest.id)
        case .reviewedToolRead:
            return try readReviewedTool(request.input, for: package, action: action)
        case .keepAwakeEffect:
            let effect = try KeepAwakeRequest(input: request.input)
            if case .appAlive = effect.mode {
                try authorize([.readFrontmostApp], permission: nil, for: package, action: action)
            }
            guard let keepAwakeEffects else { throw PluginHostServiceError.unavailable("Keep Awake") }
            try keepAwakeEffects.start(effect, owner: package.manifest.id, pluginName: package.manifest.name,
                                      admittedOwner: effectAdmission?.effect) {
                if let registry = pluginRegistry {
                    guard let effectAdmission, registry.isCurrent(effectAdmission.registration, for: package) else {
                        throw PluginHostServiceError.unavailable("The accepted Plugin registration is no longer current")
                    }
                }
                try authorize(.keepAwakeEffect, for: package, action: action)
                if case .appAlive = effect.mode {
                    try authorize([.readFrontmostApp], permission: nil, for: package, action: action)
                }
            }
            return .null
        case .listActivities:
            guard request.input == .null else { throw PluginHostServiceError.invalidInput("activities.list takes no input") }
            guard let activities else { throw PluginHostServiceError.unavailable("Host activities") }
            return .array(HomebrewCommandOutput.activities(activities.list(for: package.manifest.id).map(\.json)))
        case .stopActivity:
            let id = try KeepAwakeRequest.stopID(input: request.input)
            guard let activities else { throw PluginHostServiceError.unavailable("Host activities") }
            if activities.list(for: package.manifest.id).contains(where: { $0.id == id && $0.kind == "task" }), tools.canStopTasks {
                try tools.stopTask(id, owner: package.manifest.id)
                return .null
            }
            activities.stop(id, for: package.manifest.id)
            return .null
        case .readClipboardHistoryContent, .readCurrentClipboard, .presentClipboardHistory,
             .readClipboardHistory, .readSelectedText, .writeClipboard:
            return try clipboard.execute(request, for: package, action: action)
        case .readFocusedWindow, .setFocusedWindowFrame, .toggleFocusedWindowFullScreen, .restoreFocusedWindowFrame, .goToFolderInFilePanel:
            return try windows.execute(request, for: package, action: action)
        case .openLocalPath, .openURL, .identifyFrontmostApp:
            return try workspace.execute(request, for: package, action: action)
        case .captureScreen:
            return try screenCapture.execute(request, for: package, action: action)
        case .httpsRequest:
            return try network.perform(request.input, for: package, grantStore: grantStore)
        case .runAppScript:
            let call = try AppScriptCall(request.input, manifest: package.manifest, commandID: action.commandID)
            guard let control, let source = package.appScriptSources[call.script.id],
                  let registry = pluginRegistry, let owner = registry.ownerAdmission(for: package.manifest.id),
                  registry.isCurrent(owner, for: package) else {
                throw PluginHostServiceError.unavailable("App Script owner or source is unavailable")
            }
            try control.check()
            return try namingMissingApp(call.script.bundleID, in: package.manifest) {
                try externalApps.appScripts.run(call, source, control)
            }
        case .openDeepLink:
            try externalApps.openDeepLink(request.input, scope: package.manifest.scope(for: .openAppLinks))
            return .null
        case .insertText, .detectLanguage:
            return try text.execute(request, for: package, action: action)
        case .getStorageValue, .setStorageValue, .removeStorageValue, .listStorageKeys, .clearStorage:
            guard let pluginStorage else {
                throw PluginHostServiceError.unavailable("Plugin Storage")
            }
            // The Plugin bound to the connection, never one the request
            // names: a Plugin reaches only its own store.
            return try pluginStorage.answer(service, input: request.input, for: package.manifest.id,
                                            generation: storageGeneration)
        }
    }

    /// Sends the request of a Host-Fetched Section for `action`, the
    /// Plugin's Command that presented the view, and answers with the
    /// `https_request` result. Like every Host Service request it reads the
    /// Plugin's authority afresh: the Plugin must still be active, the
    /// Command must declare `contact_https`, the user must have agreed to it
    /// and the destination must be among the hosts allowed now, so taking a
    /// host back stops the next send, cached answers included. The request has the
    /// section's own budget and leaves with its Credential Uses applied.
    public func sendHostFetchedRequest(_ request: HostFetchedRequest, for action: ActionConfiguration,
                                       using registry: PluginRegistry,
                                       cancellation: HostFetchedSections.Cancellation) throws -> JSONValue {
        guard let package = registry.package(for: action.pluginID), registry.isEnabled(for: action.pluginID) else {
            throw PluginHostServiceError.unavailable("The Plugin is no longer active")
        }
        try authorize(.httpsRequest, for: package, action: action)
        return try network.send(request, for: package, grantStore: grantStore, cancellation: cancellation)
    }

    func validateHTTPSource(_ input: JSONValue, for package: PluginPackage) throws {
        try network.validate(input, for: package, grantStore: grantStore)
    }

    /// A visible-page read has no helper and the source's fifteen-second
    /// deadline; it shares the call's scope, admission and result checks.
    public func reviewedToolSourceAdapter(using registry: PluginRegistry) -> HostSourceAdapter {
        HostSourceAdapter(deadline: ReviewedToolReads.sourceDeadline,
            ownerIdentity: { registry.ownerAdmission(for: $0.pluginID).map(AnyHashable.init) },
            authorize: { [self] action, source in
                guard let package = registry.package(for: action.pluginID), registry.isEnabled(for: action.pluginID) else {
                    throw PluginHostServiceError.unavailable("The Plugin is no longer active")
                }
                try HomebrewAutoremove.check(source.input, service: ReviewedToolReads.id, manifest: package.manifest)
                try HomebrewCommandOutput.check(source.input, manifest: package.manifest)
                try HomebrewReadInput(source.input).authorize(in: package.manifest.scope(for: .readReviewedTools))
                try self.authorize(.reviewedToolRead, for: package, action: action)
            }, sample: { [self] action, source, cancellation in
                guard let package = registry.package(for: action.pluginID) else {
                    throw PluginHostServiceError.unavailable("The Plugin is no longer active")
                }
                return try readReviewedTool(source.input, for: package, action: action,
                    timeout: ReviewedToolReads.sourceDeadline, cancellation: cancellation, registry: registry)
            })
    }

    public func activitySourceAdapter(using registry: PluginRegistry) -> HostSourceAdapter {
        let snapshots = ActivitySourceSnapshots(activities: activities)
        return HostSourceAdapter(minimumInterval: 1, deadline: 1,
            deliveryInterval: { _ in LiveActivityDelivery.minimumInterval },
            ownerIdentity: { registry.ownerAdmission(for: $0.pluginID).map(AnyHashable.init) },
            authorize: { action, source in
                guard source.input == .null, registry.isEnabled(for: action.pluginID),
                      registry.package(for: action.pluginID) != nil else { throw PluginHostServiceError.unavailable("The activity owner is no longer active") }
            }, activate: snapshots.activate, retire: snapshots.retire,
            sample: { action, source, cancellation in
                guard !cancellation.isCancelled else { throw PluginHostServiceError.unavailable("The activity read was cancelled") }
                guard registry.package(for: action.pluginID) != nil else { throw PluginHostServiceError.unavailable("The activity owner is no longer active") }
                return .array(HomebrewCommandOutput.activities(snapshots.list(action, source).map(\.json)))
            })
    }

    private func readReviewedTool(_ input: JSONValue, for package: PluginPackage, action: ActionConfiguration,
                                  timeout: TimeInterval = ReviewedToolReads.callDeadline,
                                  cancellation: HostFetchedSections.Cancellation = .init(), registry: PluginRegistry? = nil) throws -> JSONValue {
        try HomebrewAutoremove.check(input, service: ReviewedToolReads.id, manifest: package.manifest)
        try HomebrewCommandOutput.check(input, manifest: package.manifest)
        let read = try HomebrewReadInput(input)
        let registry = registry ?? pluginRegistry
        let registration = registry?.ownerAdmission(for: package.manifest.id)
        let validity = ReviewedToolReadValidity()
        let revocation = grantStore.observeRevocation { owner in
            if owner == package.manifest.id { validity.revoke(); cancellation.cancel() }
        }
        defer { grantStore.removeRevocationObserver(revocation) }
        return try tools.read(input, owner: package.manifest.id, timeout: timeout, cancellation: cancellation) {
            guard validity.isCurrent else { throw PluginHostServiceError.capabilityDenied(.readReviewedTools) }
            try read.authorize(in: package.manifest.scope(for: .readReviewedTools))
            try self.authorize(.reviewedToolRead, for: package, action: action)
            if let registry {
                guard let registration, registry.isCurrent(registration, for: package), registry.isEnabled(for: package.manifest.id) else {
                    throw PluginHostServiceError.unavailable("The accepted Plugin registration is no longer current")
                }
            }
        }
    }

    /// Reads the picture of an `image` component (#81) with the authority of
    /// `action`, the session's handler, read now: a resource from the
    /// Plugin's own package, or an HTTPS address its Command may contact,
    /// under the same `contact_https` agreement and hosts as its own requests.
    /// An Image Source grants nothing of its own.
    public func loadPageImage(_ source: PluginImageSource, for action: ActionConfiguration, using registry: PluginRegistry,
                              cancellation: HostFetchedSections.Cancellation) throws -> Data {
        guard let package = registry.package(for: action.pluginID), registry.isEnabled(for: action.pluginID) else {
            throw PluginHostServiceError.unavailable("The Plugin is no longer active")
        }
        switch source {
        case .resource(let path):
            return try PluginPackageResource.read(path, in: package.rootURL)
        case .url(let url):
            try authorize(.httpsRequest, for: package, action: action)
            return try network.fetchImage(url, for: package, grantStore: grantStore, cancellation: cancellation)
        }
    }

}
