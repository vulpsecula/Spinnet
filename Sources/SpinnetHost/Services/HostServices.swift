import AppKit
import Carbon
import Darwin
import SpinnetCore

enum HostCommandError: Error, CustomStringConvertible, LocalizedError {
    case invalidInput
    case failed(String)

    var description: String {
        switch self {
        case .invalidInput:
            return "The Action input is invalid for this Host Command" // Not localized: a Host Command failure, kept in the Action failure record
        case .failed(let message):
            return message
        }
    }

    var errorDescription: String? { description }
}

/// The adapter boundary keeps real macOS integrations out of automated tests.
/// Each method represents one documented Host Command operation and returns
/// whether the external request was accepted by the system.
protocol HostCommandAdapter {
    func openApplication(_ value: String) -> Bool
    func openFile(_ path: String) -> Bool
    func openFolder(_ path: String) -> Bool
    func openURL(_ url: URL) -> Bool
    func openURL(_ url: URL, application: String) -> Bool
    func openPath(_ path: String, application: String) -> Bool
    func invokeKeyboardShortcut(_ shortcut: HostKeyboardShortcut) -> Bool
    func invokeService(name: String, input: String?) -> Bool
    func invokeShortcut(name: String, input: String?) -> Bool
    func copyText(_ text: String) -> Bool
    func pasteText() -> Bool
    func cutText() -> Bool
}

extension HostCommandAdapter {
    func openURL(_ url: URL, application: String) -> Bool { false }
    func openPath(_ path: String, application: String) -> Bool { false }
}

struct HostKeyboardShortcut: Equatable, Hashable {
    let keyCode: UInt16
    let modifiers: UInt64
    var bundleID: String? = nil
}

/// AppKit and Carbon implementation of the common Host Command adapters.
/// Plugins never receive this object or the framework handles it owns.
final class AppKitHostCommandAdapter: HostCommandAdapter {
    private static let shortcutExecutionTimeout: TimeInterval = 4

    func openApplication(_ value: String) -> Bool {
        guard let url = Self.applicationURL(for: value) else { return false }
        return NSWorkspace.shared.open(url)
    }

    /// The App `value` names by its path or bundle identifier. A path to
    /// anything else names none: a script opened as an App would run in
    /// Terminal, which `PluginFileOpening` refuses.
    static func applicationURL(for value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") || trimmed.contains("/") || trimmed.hasSuffix(".app") {
            let url = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
            return PluginFileOpening.opened(by: url).isApplication ? url : nil
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: trimmed)
    }

    func openFile(_ path: String) -> Bool {
        let url = fileURL(for: path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else { return false }
        return NSWorkspace.shared.open(url)
    }

    func openFolder(_ path: String) -> Bool {
        let url = fileURL(for: path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return false }
        return NSWorkspace.shared.open(url)
    }

    func openURL(_ url: URL) -> Bool {
        LinkOpener().open(url)
    }

    func openURL(_ url: URL, application: String) -> Bool {
        LinkOpener().open(url, application: application)
    }

    /// Whether the file or folder and the App exist, so macOS was asked to
    /// open one in the other. No other App is tried.
    func openPath(_ path: String, application: String) -> Bool {
        let url = fileURL(for: path)
        guard FileManager.default.fileExists(atPath: url.path),
              let app = Self.applicationURL(for: application) else { return false }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        return true
    }

    func invokeKeyboardShortcut(_ shortcut: HostKeyboardShortcut) -> Bool {
        guard let keyDown = CGEvent(
            keyboardEventSource: nil,
            virtualKey: CGKeyCode(shortcut.keyCode),
            keyDown: true
        ), let keyUp = CGEvent(
            keyboardEventSource: nil,
            virtualKey: CGKeyCode(shortcut.keyCode),
            keyDown: false
        ) else { return false }

        let flags = CGEventFlags(rawValue: shortcut.modifiers)
        keyDown.flags = flags
        keyUp.flags = flags
        if let bundleID = shortcut.bundleID,
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.caseInsensitiveCompare(bundleID) != .orderedSame { return false }
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }

    func invokeService(name: String, input: String?) -> Bool {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        if let input {
            guard pasteboard.setString(input, forType: .string) else { return false }
        }
        return NSPerformService(name, pasteboard)
    }

    func invokeShortcut(name: String, input: String?) -> Bool {
        // The URL scheme only reports that the Shortcuts app accepted the
        // request. The public command-line interface waits for the Shortcut
        // to run and returns a failure for an unknown name or failed action.
        let inputURL: URL?
        if let input {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("spinnet-shortcut-input-\(UUID().uuidString).txt")
            do {
                try Data(input.utf8).write(to: url, options: .atomic)
            } catch {
                return false
            }
            inputURL = url
        } else {
            inputURL = nil
        }
        defer {
            if let inputURL {
                try? FileManager.default.removeItem(at: inputURL)
            }
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name] + (inputURL.map { ["--input-path", $0.path] } ?? [])
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let deadline = Date(timeIntervalSinceNow: Self.shortcutExecutionTimeout)
            while process.isRunning {
                let remaining = deadline.timeIntervalSinceNow
                guard remaining > 0 else {
                    _ = Darwin.kill(process.processIdentifier, SIGKILL)
                    process.waitUntilExit()
                    return false
                }
                Thread.sleep(forTimeInterval: min(0.01, remaining))
            }
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    func copyText(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        guard pasteboard.clearContents() != 0 else { return false }
        return pasteboard.setString(text, forType: .string)
    }

    func pasteText() -> Bool {
        invokeKeyboardShortcut(Self.commandShortcut(for: UInt16(kVK_ANSI_V)))
    }

    func cutText() -> Bool {
        invokeKeyboardShortcut(Self.commandShortcut(for: UInt16(kVK_ANSI_X)))
    }

    private static func commandShortcut(for keyCode: UInt16) -> HostKeyboardShortcut {
        HostKeyboardShortcut(
            keyCode: keyCode,
            modifiers: UInt64(CGEventFlags.maskCommand.rawValue)
        )
    }

    private func fileURL(for path: String) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded)
    }


}

/// The Host-level executor validates and authorizes a Command before handing
/// it to an external adapter. Contextual execution is used by the registry
/// path so a Plugin cannot do more than the user agreed to.
final class AppKitHostCommandExecutor: ContextualHostCommandExecutor, CatalogueCommandExecutor {
    private let adapter: HostCommandAdapter
    private let fileOpening: PluginFileOpening
    private let grantStore: PluginCapabilityGrantStore?
    private let systemPermissionCheck: (PluginSystemPermission) -> Bool
    private let selectedTextProvider: (() throws -> String)?
    private let feedbackPresenter: (String) -> Void
    /// Starts a capture of the source a Screenshot Host Command names, as the
    /// Screenshot Plugin Settings say.
    private let screenCapture: (ScreenCaptureSource) throws -> Void
    /// Shows a `host.toast` Command's message near the pointer.
    private let toastPresenter: (String) -> Void
    /// Opens a Plugin's Plugin Settings sheet, for `host.showPluginSettings`.
    private let pluginSettingsPresenter: (PluginID) -> Void

    init(
        adapter: HostCommandAdapter = AppKitHostCommandAdapter(),
        fileOpening: PluginFileOpening = PluginFileOpening(),
        grantStore: PluginCapabilityGrantStore? = nil,
        systemPermissionCheck: @escaping (PluginSystemPermission) -> Bool = { permission in
            switch permission {
            case .accessibility:
                return AXIsProcessTrusted()
            case .screenRecording:
                return CGPreflightScreenCaptureAccess()
            }
        },
        selectedTextProvider: (() throws -> String)? = nil,
        feedbackPresenter: @escaping (String) -> Void = { _ in },
        screenCapture: @escaping (ScreenCaptureSource) throws -> Void = { _ in
            throw PluginHostServiceError.unavailable("Screen capture")
        },
        toastPresenter: @escaping (String) -> Void = { _ in },
        pluginSettingsPresenter: @escaping (PluginID) -> Void = { _ in }
    ) {
        self.adapter = adapter
        self.fileOpening = fileOpening
        self.grantStore = grantStore
        self.systemPermissionCheck = systemPermissionCheck
        self.selectedTextProvider = selectedTextProvider
        self.feedbackPresenter = feedbackPresenter
        self.screenCapture = screenCapture
        self.toastPresenter = toastPresenter
        self.pluginSettingsPresenter = pluginSettingsPresenter
    }

    func execute(_ action: ActionConfiguration) throws -> JSONValue {
        try execute(action, package: nil)
    }

    func execute(_ action: ActionConfiguration, in package: PluginPackage) throws -> JSONValue {
        try execute(action, package: package)
    }

    private func execute(
        _ action: ActionConfiguration,
        package: PluginPackage?
    ) throws -> JSONValue {
        guard action.execution == .host,
              let command = action.hostCommand else {
            throw HostCommandExecutionError.invalidInput("Action does not contain a Host Command")
        }

        try checkRegistration(of: action, in: package)
        try authorize(action, package: package)
        return try perform(command, input: action.input, for: action, package: package)
    }

    // MARK: Commands naming a catalogue ID

    /// A Command naming a catalogue ID that the internal adapter performs as `command`:
    /// the same registration and authority checks, with the operation's
    /// Capabilities, and the same effect.
    func perform(_ command: HostCommand, input: JSONValue, for action: ActionConfiguration,
                 in package: PluginPackage) throws -> JSONValue {
        try checkRegistration(of: action, in: package)
        try authorize(action, package: package)
        return try perform(command, input: input, for: action, package: package)
    }

    func showToast(_ text: String, for action: ActionConfiguration) throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HostCommandExecutionError.invalidInput("Expected a message")
        }
        toastPresenter(text)
    }

    func showPluginSettings(for action: ActionConfiguration) throws {
        pluginSettingsPresenter(action.pluginID)
    }

    private func checkRegistration(of action: ActionConfiguration, in package: PluginPackage?) throws {
        if let package {
            guard package.manifest.id == action.pluginID,
                  let declared = package.manifest.commands.first(where: { $0.id == action.commandID }),
                  declared.matchesExecutableDefinition(action.declaredCommand) else {
                throw HostCommandExecutionError.unavailable("Command is no longer registered")
            }
        }
    }

    /// Opens `path` in the App `input` names, or by default. A path the
    /// manifest gives is the Plugin's choice, one in the user's configuration
    /// is theirs.
    private func opened(_ path: String, by input: JSONValue, for action: ActionConfiguration, in package: PluginPackage?,
                        otherwise open: (String) -> Bool) throws -> Bool {
        var application: String?
        if case .object(let fields) = input, case .string(let named)? = fields["application"] { application = named }
        if let package, let operation = action.hostServiceID.flatMap(HostServiceCatalogue.operation),
           operation.inputGiven(by: package.manifest, to: action.declaredCommand)["path"]?.contains(.string(path)) == true,
           let refusal = fileOpening.refusal(toOpen: URL(fileURLWithPath: (path as NSString).expandingTildeInPath),
                                             in: application) {
            throw HostCommandExecutionError.unavailable(refusal)
        }
        return application.map { adapter.openPath(path, application: $0) } ?? open(path)
    }

    private func perform(_ command: HostCommand, input: JSONValue, for action: ActionConfiguration,
                         package: PluginPackage?) throws -> JSONValue {
        guard command.isValidInput(input) else {
            throw HostCommandExecutionError.invalidInput(
                "Input is invalid for \(command.rawValue)" // Not localized: a Host Command failure, kept in the Action failure record
            )
        }

        switch command {
        case .openURL:
            guard let url = command.resolvedURL(from: input),
                  let value = stringValue(from: input, keys: command.valueKeys) else {
                throw HostCommandExecutionError.invalidInput("Expected a URL string")
            }
            let opened: Bool
            if case .object(let fields) = input, case .string(let application)? = fields["application"] {
                opened = adapter.openURL(url, application: application)
            } else { opened = adapter.openURL(url) }
            guard opened else {
                throw HostCommandExecutionError.failed("The URL could not be opened")
            }
            return .object(["opened": .string(value)])
        case .openApplication:
            let value = try requiredString(
                from: input,
                keys: command.valueKeys,
                description: "an application path or bundle identifier" // Not localized: a Host Command failure, kept in the Action failure record
            )
            guard adapter.openApplication(value) else {
                throw HostCommandExecutionError.unavailable("The application is not available")
            }
            return .object(["opened": .string(value)])
        case .openFile:
            let path = try requiredString(
                from: input,
                keys: command.valueKeys,
                description: "a file path" // Not localized: a Host Command failure, kept in the Action failure record
            )
            guard try opened(path, by: input, for: action, in: package, otherwise: adapter.openFile) else {
                throw HostCommandExecutionError.unavailable("The file is not available")
            }
            return .object(["opened": .string(path)])
        case .openFolder:
            let path = try requiredString(
                from: input,
                keys: command.valueKeys,
                description: "a folder path" // Not localized: a Host Command failure, kept in the Action failure record
            )
            guard try opened(path, by: input, for: action, in: package, otherwise: adapter.openFolder) else {
                throw HostCommandExecutionError.unavailable("The folder is not available")
            }
            return .object(["opened": .string(path)])
        case .invokeKeyboardShortcut:
            let shortcut = try parseKeyboardShortcut(input)
            guard adapter.invokeKeyboardShortcut(shortcut) else {
                throw HostCommandExecutionError.failed("The keyboard shortcut could not be sent")
            }
            return .object(["posted": .bool(true)])
        case .invokeService:
            let request = try namedRequest(
                from: input,
                keys: command.valueKeys,
                description: "a macOS Service name" // Not localized: a Host Command failure, kept in the Action failure record
            )
            guard adapter.invokeService(name: request.name, input: request.input) else {
                throw HostCommandExecutionError.failed("The macOS Service could not be invoked")
            }
            return .object(["invoked": .string(request.name)])
        case .invokeShortcut:
            let request = try namedRequest(
                from: input,
                keys: command.valueKeys,
                description: "a Shortcut name" // Not localized: a Host Command failure, kept in the Action failure record
            )
            guard adapter.invokeShortcut(name: request.name, input: request.input) else {
                throw HostCommandExecutionError.failed("The Shortcut could not be invoked")
            }
            return .object(["invoked": .string(request.name)])
        case .copyText:
            let text: String
            if input == .null {
                guard let selectedTextProvider else {
                    throw HostCommandExecutionError.unavailable(
                        "Selected text is unavailable from the Host" // Not localized: a Host Command failure, kept in the Action failure record
                    )
                }
                text = try selectedTextProvider()
            } else {
                text = try requiredString(
                    from: input,
                    keys: command.valueKeys,
                    description: "text to copy", // Not localized: a Host Command failure, kept in the Action failure record
                    allowEmpty: true
                )
            }
            guard adapter.copyText(text) else {
                throw HostCommandExecutionError.failed("The clipboard could not be updated")
            }
            return .object(["copied": .string(text)])
        case .pasteText:
            guard adapter.pasteText() else {
                throw HostCommandExecutionError.failed("The clipboard could not be pasted")
            }
            return .object(["pasted": .bool(true)])
        case .cutText:
            guard adapter.cutText() else {
                throw HostCommandExecutionError.failed("The selection could not be cut")
            }
            return .object(["cut": .bool(true)])
        case .presentFeedback:
            let message = try requiredString(
                from: input,
                keys: command.valueKeys,
                description: "a feedback message" // Not localized: a Host Command failure, kept in the Action failure record
            )
            feedbackPresenter(message)
            return .object(["presented": .string(message)])
        case .captureArea, .captureFullScreen, .captureWindow:
            guard let source = command.captureSource else {
                throw HostCommandExecutionError.invalidInput("Not a capture Host Command")
            }
            // Starting the capture is the Action; the user finishes or
            // cancels it on screen afterwards.
            do {
                try screenCapture(source)
            } catch PluginHostServiceError.unavailable(let reason) {
                throw HostCommandExecutionError.unavailable(reason)
            } catch PluginHostServiceError.failed(let reason) {
                throw HostCommandExecutionError.failed(reason)
            }
            return .null
        case .openDeepLink:
            // The Action runner opens it through `open_deep_link`, which
            // needs the Plugin's scope; there is no link without one.
            throw HostCommandExecutionError.unavailable("A Deep Link Template opens through its Plugin's scope")
        }
    }

    private func authorize(_ action: ActionConfiguration, package: PluginPackage?) throws {
        let required = package?.manifest.requiredCapabilities(for: action.declaredCommand)
            ?? action.hostCommand?.requiredCapability.map { [$0] } ?? []
        for capability in required {
            guard let package, let grantStore,
                  grantStore.allows(capability, for: action.commandID, in: package.manifest) else {
                throw HostCommandExecutionError.capabilityDenied(capability)
            }
        }
        let permissions = package?.manifest.requiredSystemPermissions(for: action.declaredCommand)
            ?? action.hostCommand?.requiredSystemPermission.map { [$0] } ?? []
        for permission in permissions where !systemPermissionCheck(permission) {
            throw HostCommandExecutionError.systemPermissionDenied(permission)
        }
    }

    private func requiredString(
        from input: JSONValue,
        keys: [String],
        description: String,
        allowEmpty: Bool = false
    ) throws -> String {
        if allowEmpty {
            switch input {
            case .string(let value):
                return value
            case .object(let values):
                for key in keys {
                    if case .string(let value) = values[key] { return value }
                }
            default:
                break
            }
        }
        guard let value = stringValue(from: input, keys: keys) else {
            throw HostCommandExecutionError.invalidInput("Expected \(description)")
        }
        return value
    }

    private func namedRequest(
        from input: JSONValue,
        keys: [String],
        description: String
    ) throws -> (name: String, input: String?) {
        switch input {
        case .string(let name):
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw HostCommandExecutionError.invalidInput("Expected \(description)")
            }
            return (name, nil)
        case .object(let values):
            guard let name = stringValue(from: input, keys: keys) else {
                throw HostCommandExecutionError.invalidInput("Expected \(description)")
            }
            let payload: String?
            if let rawPayload = values["input"] ?? values["text"] {
                guard case .string(let value) = rawPayload else {
                    throw HostCommandExecutionError.invalidInput("Expected text input for \(description)")
                }
                payload = value
            } else {
                payload = nil
            }
            return (name, payload)
        default:
            throw HostCommandExecutionError.invalidInput("Expected \(description)")
        }
    }

    private func parseKeyboardShortcut(_ input: JSONValue) throws -> HostKeyboardShortcut {
        let parsed = try CommandKeyboardShortcutInput(input)
        let keyCode: UInt16
        switch parsed.key {
        case .virtualCode(let value): keyCode = value
        case .named(let name): keyCode = try self.keyCode(for: name)
        }
        let modifiers = parsed.modifiers.reduce(into: parsed.rawModifierFlags) { flags, modifier in
            switch modifier {
            case .command: flags |= UInt64(CGEventFlags.maskCommand.rawValue)
            case .shift: flags |= UInt64(CGEventFlags.maskShift.rawValue)
            case .option: flags |= UInt64(CGEventFlags.maskAlternate.rawValue)
            case .control: flags |= UInt64(CGEventFlags.maskControl.rawValue)
            case .function: flags |= UInt64(CGEventFlags.maskSecondaryFn.rawValue)
            case .capsLock: flags |= UInt64(CGEventFlags.maskAlphaShift.rawValue)
            }
        }
        return HostKeyboardShortcut(keyCode: keyCode, modifiers: modifiers, bundleID: parsed.bundleID)
    }

    private func keyCode(for value: String) throws -> UInt16 {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let alphaNumeric: [String: UInt16] = [
            "A": UInt16(kVK_ANSI_A), "B": UInt16(kVK_ANSI_B),
            "C": UInt16(kVK_ANSI_C), "D": UInt16(kVK_ANSI_D),
            "E": UInt16(kVK_ANSI_E), "F": UInt16(kVK_ANSI_F),
            "G": UInt16(kVK_ANSI_G), "H": UInt16(kVK_ANSI_H),
            "I": UInt16(kVK_ANSI_I), "J": UInt16(kVK_ANSI_J),
            "K": UInt16(kVK_ANSI_K), "L": UInt16(kVK_ANSI_L),
            "M": UInt16(kVK_ANSI_M), "N": UInt16(kVK_ANSI_N),
            "O": UInt16(kVK_ANSI_O), "P": UInt16(kVK_ANSI_P),
            "Q": UInt16(kVK_ANSI_Q), "R": UInt16(kVK_ANSI_R),
            "S": UInt16(kVK_ANSI_S), "T": UInt16(kVK_ANSI_T),
            "U": UInt16(kVK_ANSI_U), "V": UInt16(kVK_ANSI_V),
            "W": UInt16(kVK_ANSI_W), "X": UInt16(kVK_ANSI_X),
            "Y": UInt16(kVK_ANSI_Y), "Z": UInt16(kVK_ANSI_Z),
            "0": UInt16(kVK_ANSI_0), "1": UInt16(kVK_ANSI_1),
            "2": UInt16(kVK_ANSI_2), "3": UInt16(kVK_ANSI_3),
            "4": UInt16(kVK_ANSI_4), "5": UInt16(kVK_ANSI_5),
            "6": UInt16(kVK_ANSI_6), "7": UInt16(kVK_ANSI_7),
            "8": UInt16(kVK_ANSI_8), "9": UInt16(kVK_ANSI_9)
        ]
        if let code = alphaNumeric[key] { return code }
        let named: [String: UInt16] = [
            "RETURN": UInt16(kVK_Return), // Not localized: a key name in Action input
            "ENTER": UInt16(kVK_Return), // Not localized: a key name in Action input
            "ESCAPE": UInt16(kVK_Escape), // Not localized: a key name in Action input
            "ESC": UInt16(kVK_Escape), // Not localized: a key name in Action input
            "TAB": UInt16(kVK_Tab), // Not localized: a key name in Action input
            "SPACE": UInt16(kVK_Space), // Not localized: a key name in Action input
            "DELETE": UInt16(kVK_Delete), // Not localized: a key name in Action input
            "BACKSPACE": UInt16(kVK_Delete), // Not localized: a key name in Action input
            "LEFT": UInt16(kVK_LeftArrow), // Not localized: a key name in Action input
            "RIGHT": UInt16(kVK_RightArrow), // Not localized: a key name in Action input
            "UP": UInt16(kVK_UpArrow), // Not localized: a key name in Action input
            "DOWN": UInt16(kVK_DownArrow) // Not localized: a key name in Action input
        ]
        if let code = named[key] { return code }
        let functionKeys: [String: UInt16] = [
            "F1": UInt16(kVK_F1), "F2": UInt16(kVK_F2),
            "F3": UInt16(kVK_F3), "F4": UInt16(kVK_F4),
            "F5": UInt16(kVK_F5), "F6": UInt16(kVK_F6),
            "F7": UInt16(kVK_F7), "F8": UInt16(kVK_F8),
            "F9": UInt16(kVK_F9), "F10": UInt16(kVK_F10),
            "F11": UInt16(kVK_F11), "F12": UInt16(kVK_F12),
            "F13": UInt16(kVK_F13), "F14": UInt16(kVK_F14),
            "F15": UInt16(kVK_F15), "F16": UInt16(kVK_F16),
            "F17": UInt16(kVK_F17), "F18": UInt16(kVK_F18),
            "F19": UInt16(kVK_F19), "F20": UInt16(kVK_F20)
        ]
        if let code = functionKeys[key] { return code }
        throw HostCommandExecutionError.invalidInput("Unknown keyboard key \(value)")
    }

    private func stringValue(from input: JSONValue, keys: [String]) -> String? {
        switch input {
        case .string(let value):
            return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
        case .object(let values):
            for key in keys {
                if case .string(let value) = values[key],
                   !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return value
                }
            }
            return nil
        default:
            return nil
        }
    }
}

final class AccessibilityPermissionController {
    private let isTrustedCheck: () -> Bool
    private let requestAccess: () -> Void
    private var hasRequestedThisLaunch = false

    init(
        isTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        request: @escaping () -> Void = {
            let options = [
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
            ] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
    ) {
        isTrustedCheck = isTrusted
        requestAccess = request
    }

    var isAuthorized: Bool { isTrustedCheck() }

    func requestOnceIfNeeded() {
        guard !isAuthorized, !hasRequestedThisLaunch else { return }
        hasRequestedThisLaunch = true
        requestAccess()
    }
}

final class GlobalTriggerController {
    private enum HotKey: UInt32 {
        case invoke = 1
        case escape = 2
    }

    private var eventHandler: EventHandlerRef?
    private var invokeHotKey: EventHotKeyRef?
    private var escapeHotKey: EventHotKeyRef?
    private var mouseEventTap: MouseEventTapConnection?
    private var keyEventTap: CFMachPort?
    private var keyEventTapSource: CFRunLoopSource?
    private var mouseInterceptionTimer: Timer?
    private var knownOtherMouseEventTapIDs: Set<UInt32>?
    private var mouseGestureOrigin: CGPoint?
    private var mouseGestureDidDrag = false
    private var isCapturingMouseButton = false
    private var mouseButtonCaptureHandler: ((Int) -> Void)?
    private var capturedButtonAwaitingRelease: Int?
    private let signature = OSType(0x53504E54) // SPNT
    private let accessibilityPermission: AccessibilityPermissionController
    private let mouseButtonStateCheck: (Int) -> Bool
    private let scheduleDelay: (TimeInterval, @escaping () -> Void) -> () -> Void
    private let postEvent: (CGEvent) -> Void
    private let createMouseEventTap: (@escaping MouseEventTapHandler) -> MouseEventTapConnection?
    private let otherMouseEventTapIDs: () -> Set<UInt32>?
    private let createTrackpadTouchTap: (@escaping (TrackpadInput) -> Bool) -> MouseEventTapConnection?
    /// Reads the trackpad only while a trackpad trigger is chosen.
    private var trackpadTap: MouseEventTapConnection?
    private var trackpadClassifier: TrackpadTapClassifier?
    /// The opening delay running for fingers held still on the trackpad.
    private var cancelTrackpadHold: (() -> Void)?
    /// Whether a tap of the fingers now down opens nothing: they must be
    /// held for the opening delay, or they already opened or closed the Menu.
    private var trackpadTapIgnored = false
    private var lastTrackpadFrame: TrackpadTouchFrame?
    /// Click & Drag on the trackpad: the fingers' landing positions and the
    /// pointer where the Menu opened.
    private struct TrackpadDrag {
        let pointer: CGPoint
        let trackingSpeed: Double
        /// The screen the Menu opened on, which the selection stays on.
        let bounds: CGRect?
        var fingers: [Int: CGPoint]
        var time: TimeInterval
        var point: CGPoint
        var didDrag = false
        /// The system moves the pointer with these fingers, as three-finger
        /// drag does, so the selection follows the pointer, with the
        /// system's own tracking, instead of the fingers.
        var followsSystemPointer = false

        init(frame: TrackpadTouchFrame, pointer: CGPoint, trackingSpeed: Double, bounds: CGRect?) {
            self.pointer = pointer
            self.trackingSpeed = trackingSpeed
            self.bounds = bounds
            fingers = frame.positions
            time = frame.time
            point = pointer
        }
    }
    private var trackpadDrag: TrackpadDrag?
    /// Spinnet opened or closed the Menu with the fingers now down, so the
    /// left-button events the system makes from them are not the App's.
    private var trackpadFingersTaken = false
    /// A left-button press kept from the App whose release is still due,
    /// and the deadline that forgets it.
    private var keptLeftMouseDown = false
    private var cancelForgettingKeptPress: (() -> Void)?
    private let pointerLocation: () -> CGPoint
    /// The system's trackpad tracking speed, 0 to 3.
    private let trackingSpeed: () -> Double
    private let screenFrame: (CGPoint) -> CGRect?
    /// Moves the pointer to an AppKit screen point, so a trackpad drag ends
    /// with the pointer where the selection is, as a mouse drag does.
    private let moveCursor: (CGPoint) -> Void

    /// A trigger press the opening delay is holding back from the Current
    /// App: the press and everything recorded since, in arrival order.
    private struct HeldPress {
        enum Trigger: Equatable {
            case mouse(button: Int)
            case key(code: Int64)
        }
        let trigger: Trigger
        var events: [CGEvent]
        var pointer: CGPoint
        var cancelDelay: () -> Void
    }
    private var heldPress: HeldPress?
    /// A key whose remaining events belong to the Menu after it opened or
    /// closed, so they never reach the App on their own.
    private var swallowedKeyCode: Int64?
    /// A button whose press was handed to the App mid-press, so its
    /// remaining motion and release follow it there.
    private var handedBackButton: Int?

    /// Marks events the trigger re-delivers to the Current App ("SPNTRDLV").
    private static let redeliveryMarker: Int64 = 0x5350_4E54_5244_4C56

    /// Read the physical button before HID-stage remappers (Mac Mouse Fix,
    /// for example) consume it. A session tap is already downstream of them.
    static let mouseEventTapLocation = CGEventTapLocation.cghidEventTap

    /// A short mouse press must traverse those same HID remappers again.
    /// Posting at the session stage would bypass their click assignments.
    /// Keyboard replay retains its existing session-stage path.
    static func redeliveryLocation(for event: CGEvent) -> CGEventTapLocation {
        switch event.type {
        case .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            return mouseEventTapLocation
        default:
            return .cgSessionEventTap
        }
    }

    var configuration = MenuTriggerConfiguration()
    private(set) var keyboardShortcutRegistered = true
    private(set) var mouseInterceptionAvailable = false
    /// Runtime triggers stay off once stopped. Only an explicit Settings
    /// recording session may temporarily listen while Spinnet is switched off.
    private(set) var isRunning = false

    var onInvoke: (() -> Void)?
    var onEscape: (() -> Void)?
    var onMouseDrag: ((CGPoint) -> Void)?
    var onMouseDragRelease: ((CGPoint) -> Void)?
    var onAccessibilityPermissionChanged: ((Bool) -> Void)?
    /// Whether the Menu is open. A trigger press then closes it at once,
    /// because the opening delay governs opening only.
    var isMenuOpen: (() -> Bool)?

    /// Whether the keyboard shortcut is read from an event tap rather than
    /// registered as a system hot key: only with an opening delay, because
    /// only then must a short press be returned to the App.
    var handlesKeyboardShortcutInEventTap: Bool {
        configuration.keyboardOpeningDelay > 0 && configuration.keyboardShortcut != nil
    }

    /// True for an event the trigger re-delivered to the Current App after a
    /// press shorter than the opening delay.
    static func isRedelivered(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == redeliveryMarker
    }

    init(
        accessibilityPermission: AccessibilityPermissionController = AccessibilityPermissionController(),
        mouseButtonStateCheck: @escaping (Int) -> Bool = { buttonNumber in
            guard buttonNumber >= 0, buttonNumber < Int.bitWidth else { return false }
            let buttonMask = Int(1) << buttonNumber
            if NSEvent.pressedMouseButtons & buttonMask != 0 {
                return true
            }
            guard let button = CGMouseButton(rawValue: UInt32(buttonNumber)) else { return false }
            return CGEventSource.buttonState(
                .hidSystemState,
                button: button
            )
        },
        scheduleDelay: @escaping (TimeInterval, @escaping () -> Void) -> () -> Void = { delay, work in
            let item = DispatchWorkItem(block: work)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            return { item.cancel() }
        },
        postEvent: @escaping (CGEvent) -> Void = { $0.post(tap: GlobalTriggerController.redeliveryLocation(for: $0)) },
        createMouseEventTap: @escaping (@escaping MouseEventTapHandler) -> MouseEventTapConnection? = QuartzMouseEventTap.connect,
        otherMouseEventTapIDs: @escaping () -> Set<UInt32>? = QuartzMouseEventTap.otherButtonTapIDs,
        createTrackpadTouchTap: @escaping (@escaping (TrackpadInput) -> Bool) -> MouseEventTapConnection? = QuartzTrackpadTouchTap.connect,
        pointerLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        trackingSpeed: @escaping () -> Double = {
            UserDefaults.standard.object(forKey: "com.apple.trackpad.scaling") as? Double ?? 1 // Not localized: a file path or saved key
        },
        screenFrame: @escaping (CGPoint) -> CGRect? = { point in
            NSScreen.screens.first { $0.frame.contains(point) }?.frame
        },
        moveCursor: @escaping (CGPoint) -> Void = { GlobalTriggerController.postCursorMove(to: $0) }
    ) {
        self.accessibilityPermission = accessibilityPermission
        self.mouseButtonStateCheck = mouseButtonStateCheck
        self.scheduleDelay = scheduleDelay
        self.postEvent = postEvent
        self.createMouseEventTap = createMouseEventTap
        self.otherMouseEventTapIDs = otherMouseEventTapIDs
        self.createTrackpadTouchTap = createTrackpadTouchTap
        self.pointerLocation = pointerLocation
        self.trackingSpeed = trackingSpeed
        self.screenFrame = screenFrame
        self.moveCursor = moveCursor
    }

    func start(configuration: MenuTriggerConfiguration) -> Bool {
        stop()
        self.configuration = configuration
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let controller = Unmanaged<GlobalTriggerController>
                    .fromOpaque(context)
                    .takeUnretainedValue()
                var identifier = EventHotKeyID()
                let parameterStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &identifier
                )
                guard parameterStatus == noErr else { return parameterStatus }
                controller.handle(identifier.id)
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
        guard status == noErr else { return false }
        isRunning = true

        // Creating an event tap without Accessibility makes macOS ask for it
        // at once, over the Welcome Guide that explains why. So nothing is
        // tapped until the user grants it; the check below then installs the
        // taps within a second.
        mouseInterceptionAvailable = accessibilityPermission.isAuthorized && installMouseEventTap()
        onAccessibilityPermissionChanged?(accessibilityPermission.isAuthorized)
        // Poll connection health and active button-filter changes, not the
        // mouse model. Drivers may recreate or enable taps on a device change.
        // No permission prompt is opened by this recovery path.
        scheduleMouseInterceptionChecks()
        reconcileTrackpadTap()

        keyboardShortcutRegistered = registerInvokeShortcut()
        return true
    }

    func apply(_ configuration: MenuTriggerConfiguration) -> Bool {
        handHeldPressBack()
        let trackpadChanged = configuration.trackpadTrigger != self.configuration.trackpadTrigger
        self.configuration = configuration
        guard isRunning else { return true }
        mouseGestureOrigin = nil
        mouseGestureDidDrag = false
        if trackpadChanged { reconcileTrackpadTap() } else { resetTrackpadGesture() }
        if let invokeHotKey {
            UnregisterEventHotKey(invokeHotKey)
            self.invokeHotKey = nil
        }
        keyboardShortcutRegistered = registerInvokeShortcut()
        return keyboardShortcutRegistered
    }

    @discardableResult
    func handleMouseButton(_ buttonNumber: Int) -> Bool {
        guard buttonNumber == configuration.mouseButton else { return false }
        onInvoke?()
        return true
    }

    func interceptMouseEvent(
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            mouseEventTap?.enable()
            return Unmanaged.passUnretained(event)
        }
        guard type == .mouseMoved
                || type == .otherMouseDown
                || type == .otherMouseUp
                || type == .otherMouseDragged else {
            return Unmanaged.passUnretained(event)
        }
        if Self.isRedelivered(event) { return Unmanaged.passUnretained(event) }
        if let capturedButtonAwaitingRelease {
            let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            // Some drivers emit ordinary motion while an extra button is
            // down. It can move the pointer but must not recover a gesture.
            if type == .mouseMoved { return Unmanaged.passUnretained(event) }
            if button == capturedButtonAwaitingRelease {
                if type == .otherMouseUp {
                    self.capturedButtonAwaitingRelease = nil
                    // Never invalidate the native connection in its callback.
                    DispatchQueue.main.async { [weak self] in self?.endIdleMouseCapture() }
                }
                return nil
            }
        }
        if isCapturingMouseButton, type == .otherMouseDown {
            let buttonNumber = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            guard MouseTriggerButton.isSupported(buttonNumber) else {
                return Unmanaged.passUnretained(event)
            }
            let captureHandler = mouseButtonCaptureHandler
            capturedButtonAwaitingRelease = buttonNumber
            isCapturingMouseButton = false
            mouseButtonCaptureHandler = nil
            captureHandler?(buttonNumber)
            return nil
        }
        if isCapturingMouseButton {
            return Unmanaged.passUnretained(event)
        }
        if !isRunning, mouseEventTap != nil { return Unmanaged.passUnretained(event) }
        if let handedBackButton, type != .mouseMoved {
            let buttonNumber = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            if type == .otherMouseDragged || buttonNumber == handedBackButton {
                if type == .otherMouseUp, buttonNumber == handedBackButton { self.handedBackButton = nil }
                return Unmanaged.passUnretained(event)
            }
        }
        if case .mouse(let heldButton)? = heldPress?.trigger {
            return continueHeldMousePress(button: heldButton, type: type, event: event)
        }

        if type == .mouseMoved || type == .otherMouseDragged {
            let gestureWasTracked = trackMouseGestureMotion(event)
            if type == .mouseMoved {
                return Unmanaged.passUnretained(event)
            }
            if gestureWasTracked {
                return nil
            }
        }

        let buttonNumber = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        guard buttonNumber == configuration.mouseButton else {
            return Unmanaged.passUnretained(event)
        }
        switch type {
        case .otherMouseDown:
            guard mouseGestureOrigin == nil else { return nil }
            if configuration.mouseOpeningDelay > 0, isMenuOpen?() != true {
                holdPress(.mouse(button: buttonNumber), event: event, delay: configuration.mouseOpeningDelay)
                return nil
            }
            mouseGestureOrigin = event.location
            mouseGestureDidDrag = false
            onInvoke?()
        case .otherMouseDragged:
            _ = trackMouseGestureMotion(event)
        case .otherMouseUp:
            if configuration.mouseClickDragEnabled, mouseGestureDidDrag {
                onMouseDragRelease?(appKitScreenLocation(for: event))
            }
            mouseGestureOrigin = nil
            mouseGestureDidDrag = false
        default:
            break
        }
        return nil
    }

    /// Events of the trigger button while its press is held back: motion is
    /// recorded for the App, and an early release hands the whole press back.
    private func continueHeldMousePress(
        button: Int,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        switch type {
        case .mouseMoved:
            heldPress?.pointer = event.location
            return Unmanaged.passUnretained(event)
        case .otherMouseDragged:
            heldPress?.events.append(event.copy() ?? event)
            heldPress?.pointer = event.location
            return nil
        case .otherMouseUp where Int(event.getIntegerValueField(.mouseEventButtonNumber)) == button:
            heldPress?.events.append(event.copy() ?? event)
            handHeldPressBack()
            handedBackButton = nil
            return nil
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: Opening delay

    private func holdPress(_ trigger: HeldPress.Trigger, event: CGEvent, delay: TimeInterval) {
        let cancelDelay = scheduleDelay(delay) { [weak self] in
            self?.openHeldPress()
        }
        heldPress = HeldPress(
            trigger: trigger,
            events: [event.copy() ?? event],
            pointer: event.location,
            cancelDelay: cancelDelay
        )
    }

    /// The trigger was held for the opening delay: its events belong to the
    /// Menu, which opens where the pointer is now.
    private func openHeldPress() {
        guard let press = heldPress else { return }
        heldPress = nil
        switch press.trigger {
        case .mouse:
            mouseGestureOrigin = press.pointer
            mouseGestureDidDrag = false
        case .key(let code):
            swallowedKeyCode = code
        }
        onInvoke?()
    }

    /// Returns a held press to the Current App: the original events in
    /// order, marked so this trigger lets them through. A press still down
    /// keeps going to the App until it is released.
    private func handHeldPressBack() {
        guard let press = heldPress else { return }
        heldPress = nil
        press.cancelDelay()
        if case .mouse(let button) = press.trigger { handedBackButton = button }
        for event in press.events {
            event.setIntegerValueField(.eventSourceUserData, value: Self.redeliveryMarker)
            postEvent(event)
        }
    }

    // MARK: Trackpad

    /// How far, in screen points, a trigger gesture must move from where the
    /// Menu opened before it is a drag that selects.
    static let dragThreshold: CGFloat = 8

    /// How the selection follows fingers on the trackpad with Click & Drag,
    /// in screen points per point of finger travel: like the pointer, slow
    /// motion is precise and fast motion is accelerated, up to the speed in
    /// points per second where the gain stops growing. The system's tracking
    /// speed scales both.
    static let trackpadDragGain: (slow: CGFloat, fast: CGFloat, fullSpeed: CGFloat) = (1.3, 4.5, 500)

    static func trackpadDragGain(speed: CGFloat, trackingSpeed: Double) -> CGFloat {
        let scale = CGFloat(0.5 + 0.5 * min(max(trackingSpeed, 0), 3))
        let ramp = min(speed / trackpadDragGain.fullSpeed, 1)
        return scale * (trackpadDragGain.slow + (trackpadDragGain.fast - trackpadDragGain.slow) * ramp)
    }

    /// Returns whether a left-button event is kept from the App: every one
    /// while Spinnet has taken the fingers, as three-finger drag makes them,
    /// and afterwards the late release of a press it kept.
    func receiveTrackpadInput(_ input: TrackpadInput) -> Bool {
        switch input {
        case .frame(let frame):
            receiveTrackpadFrame(frame)
            return false
        case .leftMouse(let type, let location):
            if trackpadFingersTaken {
                switch type {
                case .leftMouseDown: keptLeftMouseDown = true
                case .leftMouseDragged: followSystemPointer(to: location)
                default: forgetKeptLeftMouseDown()
                }
                return true
            }
            guard keptLeftMouseDown else { return false }
            // A new press is the user's own click, whose release is its own.
            if type != .leftMouseDragged { forgetKeptLeftMouseDown() }
            return type != .leftMouseDown
        }
    }

    /// One frame of fingers on the trackpad. The chosen number of fingers
    /// must rest, still, for the trackpad opening delay, at least 250 ms, to
    /// open the Menu; an earlier lift or any motion leaves the gesture to the
    /// App and the system. While the Menu is open, a tap of those fingers
    /// closes it, and with Click & Drag their landing does. With Click &
    /// Drag, the selection follows the fingers that opened the Menu until
    /// they lift.
    func receiveTrackpadFrame(_ frame: TrackpadTouchFrame) {
        defer { if frame.touches.isEmpty { releaseTrackpadFingers() } }
        guard let fingerCount = configuration.trackpadTrigger.fingerCount else {
            resetTrackpadGesture()
            return
        }
        if trackpadClassifier?.fingerCount != fingerCount {
            trackpadClassifier = TrackpadTapClassifier(fingerCount: fingerCount)
        }
        lastTrackpadFrame = frame
        let event = trackpadClassifier?.receive(frame)
        if trackpadDrag != nil {
            continueTrackpadDrag(frame)
            return
        }
        guard let event else { return }
        HostLog.trigger.debug("Trackpad \(fingerCount, privacy: .public)-finger gesture: \(String(describing: event), privacy: .public)")
        switch event {
        case .began:
            if isMenuOpen?() != true {
                trackpadTapIgnored = true
                cancelTrackpadHold = scheduleDelay(configuration.trackpadOpeningDelay) { [weak self] in
                    self?.cancelTrackpadHold = nil
                    self?.finishTrackpadHold()
                }
            } else if configuration.trackpadClickDragEnabled, trackpadClassifier?.claimHold() == true {
                trackpadTapIgnored = true
                toggleFromTrackpad(dragging: false)
            }
        case .tap:
            let ignored = trackpadTapIgnored
            endTrackpadHold()
            if !ignored { onInvoke?() }
        case .cancelled:
            endTrackpadHold()
        }
    }

    /// The fingers stayed down and still for the opening delay. A Menu that
    /// opened some other way meanwhile is left open.
    private func finishTrackpadHold() {
        guard trackpadClassifier?.claimHold() == true, isMenuOpen?() != true else { return }
        toggleFromTrackpad(dragging: true)
    }

    /// Toggles the Menu for fingers that are still down. With Click & Drag,
    /// an opening Menu then follows them from where they are now.
    private func toggleFromTrackpad(dragging: Bool) {
        trackpadFingersTaken = true
        onInvoke?()
        guard dragging, configuration.trackpadClickDragEnabled, let frame = lastTrackpadFrame else { return }
        let pointer = pointerLocation()
        trackpadDrag = TrackpadDrag(frame: frame, pointer: pointer, trackingSpeed: trackingSpeed(),
                                    bounds: screenFrame(pointer))
    }

    /// Moves the selection by the fingers' mean motion since the last frame,
    /// accelerated like the pointer, and runs what is under it when every
    /// finger has lifted after a drag. A finger landing or lifting does not
    /// move it, and a Menu closed meanwhile, by Escape for example, ends it.
    private func continueTrackpadDrag(_ frame: TrackpadTouchFrame) {
        guard var drag = trackpadDrag else { return }
        guard isMenuOpen?() != false else {
            trackpadDrag = nil
            return
        }
        guard !frame.touches.isEmpty else {
            trackpadDrag = nil
            endTrackpadHold()
            if drag.didDrag { onMouseDragRelease?(drag.point) }
            return
        }
        guard !drag.followsSystemPointer else { return }
        let steps = frame.touches.compactMap { touch in
            drag.fingers[touch.id].map {
                CGPoint(x: (touch.position.x - $0.x) * frame.deviceSize.width,
                        y: (touch.position.y - $0.y) * frame.deviceSize.height)
            }
        }
        let interval = max(frame.time - drag.time, 1.0 / 120)
        drag.fingers = frame.positions
        drag.time = frame.time
        if !steps.isEmpty {
            let step = CGPoint(x: steps.map(\.x).reduce(0, +) / CGFloat(steps.count),
                               y: steps.map(\.y).reduce(0, +) / CGFloat(steps.count))
            let gain = Self.trackpadDragGain(speed: hypot(step.x, step.y) / CGFloat(interval),
                                             trackingSpeed: drag.trackingSpeed)
            drag.point.x += step.x * gain
            drag.point.y += step.y * gain
            if let bounds = drag.bounds {
                drag.point.x = min(max(drag.point.x, bounds.minX), bounds.maxX - 1)
                drag.point.y = min(max(drag.point.y, bounds.minY), bounds.maxY - 1)
            }
        }
        let moved = drag.point != trackpadDrag?.point
        updateTrackpadSelection(drag)
        if moved { moveCursor(drag.point) }
    }

    /// The system dragged the pointer to `location` with the fingers Spinnet
    /// took: from now on the selection is where the pointer is.
    private func followSystemPointer(to location: CGPoint) {
        guard var drag = trackpadDrag, isMenuOpen?() != false else { return }
        drag.followsSystemPointer = true
        drag.point = location
        updateTrackpadSelection(drag)
    }

    /// Selects at the drag's point once it is a drag: far enough from where
    /// the Menu opened.
    private func updateTrackpadSelection(_ drag: TrackpadDrag) {
        var drag = drag
        let moved = drag.point != trackpadDrag?.point
        if hypot(drag.point.x - drag.pointer.x, drag.point.y - drag.pointer.y) >= Self.dragThreshold {
            drag.didDrag = true
        }
        trackpadDrag = drag
        if moved, drag.didDrag { onMouseDrag?(drag.point) }
    }

    /// Posts pointer motion to `point`, in AppKit screen coordinates, at the
    /// HID stage where real motion enters, marked so Spinnet's own mouse
    /// trigger lets it through.
    static func postCursorMove(to point: CGPoint) {
        guard let primary = NSScreen.screens.first,
              let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                  mouseCursorPosition: CGPoint(x: point.x, y: primary.frame.maxY - point.y),
                                  mouseButton: .left) else { return }
        event.setIntegerValueField(.eventSourceUserData, value: redeliveryMarker)
        event.post(tap: mouseEventTapLocation)
    }

    /// Every finger has lifted. A kept press's release usually follows at
    /// once; a later one is kept only briefly, so a release that never comes
    /// cannot swallow the user's next one.
    private func releaseTrackpadFingers() {
        guard trackpadFingersTaken else { return }
        trackpadFingersTaken = false
        guard keptLeftMouseDown, cancelForgettingKeptPress == nil else { return }
        cancelForgettingKeptPress = scheduleDelay(0.5) { [weak self] in
            self?.cancelForgettingKeptPress = nil
            self?.forgetKeptLeftMouseDown()
        }
    }

    private func forgetKeptLeftMouseDown() {
        cancelForgettingKeptPress?()
        cancelForgettingKeptPress = nil
        keptLeftMouseDown = false
    }

    private func endTrackpadHold() {
        cancelTrackpadHold?()
        cancelTrackpadHold = nil
        trackpadTapIgnored = false
    }

    /// Forgets the fingers now down, as when the trigger changes mid-gesture.
    private func resetTrackpadGesture() {
        endTrackpadHold()
        trackpadClassifier = nil
        trackpadDrag = nil
        lastTrackpadFrame = nil
        trackpadFingersTaken = false
        forgetKeptLeftMouseDown()
    }

    /// Listens to the trackpad's touches while Spinnet is on and a trackpad
    /// trigger is chosen, and stops listening otherwise. Like the mouse tap,
    /// it needs Accessibility.
    private func reconcileTrackpadTap() {
        resetTrackpadGesture()
        trackpadTap?.invalidate()
        trackpadTap = nil
        guard isRunning, configuration.trackpadTrigger.fingerCount != nil,
              accessibilityPermission.isAuthorized else { return }
        trackpadTap = createTrackpadTouchTap { [weak self] input in
            self?.receiveTrackpadInput(input) ?? false
        }
    }

    /// The keyboard shortcut read from the event tap, used only with an
    /// opening delay. Without one, the shortcut is a system hot key.
    func interceptKeyEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let keyEventTap { CGEvent.tapEnable(tap: keyEventTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown || type == .keyUp,
              handlesKeyboardShortcutInEventTap,
              !Self.isRedelivered(event),
              let shortcut = configuration.keyboardShortcut else {
            return Unmanaged.passUnretained(event)
        }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if case .key(let heldCode)? = heldPress?.trigger, heldCode == keyCode {
            heldPress?.events.append(event.copy() ?? event)
            if type == .keyUp { handHeldPressBack() }
            return nil
        }
        if swallowedKeyCode == keyCode {
            if type == .keyUp { swallowedKeyCode = nil }
            return nil
        }
        guard type == .keyDown,
              keyCode == Int64(shortcut.keyCode),
              Self.carbonModifiers(of: event.flags) == shortcut.modifiers,
              heldPress == nil else {
            return Unmanaged.passUnretained(event)
        }
        if isMenuOpen?() == true {
            swallowedKeyCode = keyCode
            onInvoke?()
        } else {
            holdPress(.key(code: keyCode), event: event, delay: configuration.keyboardOpeningDelay)
        }
        return nil
    }

    private static func carbonModifiers(of flags: CGEventFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.maskCommand) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.maskControl) { modifiers |= UInt32(controlKey) }
        if flags.contains(.maskAlternate) { modifiers |= UInt32(optionKey) }
        if flags.contains(.maskShift) { modifiers |= UInt32(shiftKey) }
        return modifiers
    }

    @discardableResult
    private func trackMouseGestureMotion(_ event: CGEvent) -> Bool {
        guard configuration.mouseClickDragEnabled else { return false }
        if mouseGestureOrigin == nil,
           configuration.mouseButton >= 3,
           mouseButtonStateCheck(configuration.mouseButton) {
            mouseGestureOrigin = event.location
            mouseGestureDidDrag = false
            onInvoke?()
            return true
        }
        guard let origin = mouseGestureOrigin else { return false }
        let distance = hypot(event.location.x - origin.x, event.location.y - origin.y)
        guard distance >= Self.dragThreshold else { return true }
        mouseGestureDidDrag = true
        onMouseDrag?(appKitScreenLocation(for: event))
        return true
    }

    private func appKitScreenLocation(for event: CGEvent) -> CGPoint {
        NSEvent(cgEvent: event)?.locationInWindow ?? NSEvent.mouseLocation
    }

    func setMouseButtonCaptureActive(
        _ isActive: Bool,
        onCapture: ((Int) -> Void)? = nil
    ) {
        if isActive { handHeldPressBack() }
        isCapturingMouseButton = isActive
        mouseButtonCaptureHandler = isActive ? onCapture : nil
        mouseGestureOrigin = nil
        mouseGestureDidDrag = false
        if isActive {
            // A fresh head insertion is required even when the old tap is
            // healthy: another utility may have inserted ahead of it.
            _ = installMouseEventTap()
            scheduleMouseInterceptionChecks()
        } else {
            endIdleMouseCapture()
        }
    }

    private func endIdleMouseCapture() {
        guard !isRunning, !isCapturingMouseButton, capturedButtonAwaitingRelease == nil else { return }
        mouseInterceptionTimer?.invalidate()
        mouseInterceptionTimer = nil
        mouseEventTap?.invalidate()
        mouseEventTap = nil
        mouseInterceptionAvailable = false
        knownOtherMouseEventTapIDs = nil
    }

    func retryMouseInterceptionIfAuthorized() {
        guard isRunning || isCapturingMouseButton,
              accessibilityPermission.isAuthorized else { return }
        if isRunning, configuration.trackpadTrigger.fingerCount != nil, trackpadTap?.isEnabled != true {
            reconcileTrackpadTap()
        }
        let otherTapIDs = otherMouseEventTapIDs()
        let filtersChanged = otherTapIDs != nil && otherTapIDs != knownOtherMouseEventTapIDs
        guard mouseEventTap?.isEnabled != true || filtersChanged else { return }
        // Replacing a tap mid-press can split its down/up across different
        // filters. Let that press finish, then recover on the next check.
        guard heldPress == nil, mouseGestureOrigin == nil,
              handedBackButton == nil, capturedButtonAwaitingRelease == nil else { return }
        let wasAvailable = mouseInterceptionAvailable
        _ = installMouseEventTap()
        // The first tap after the permission arrives: a shortcut with an
        // opening delay can now be read from its own tap, too.
        if isRunning, !wasAvailable, handlesKeyboardShortcutInEventTap, keyEventTap == nil {
            if let invokeHotKey {
                UnregisterEventHotKey(invokeHotKey)
                self.invokeHotKey = nil
            }
            keyboardShortcutRegistered = registerInvokeShortcut()
        }
        onAccessibilityPermissionChanged?(accessibilityPermission.isAuthorized)
    }

    private func scheduleMouseInterceptionChecks() {
        guard mouseInterceptionTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.retryMouseInterceptionIfAuthorized()
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        mouseInterceptionTimer = timer
    }

    @discardableResult
    private func installMouseEventTap() -> Bool {
        guard let tap = createMouseEventTap({ [weak self] type, event in
            guard let self else { return Unmanaged.passUnretained(event) }
            return self.interceptMouseEvent(type: type, event: event)
        }) else {
            // Keep an existing connection when refreshing priority fails.
            mouseInterceptionAvailable = mouseEventTap?.isEnabled == true
            return false
        }
        mouseEventTap?.invalidate()
        mouseEventTap = tap
        mouseInterceptionAvailable = true
        knownOtherMouseEventTapIDs = otherMouseEventTapIDs()
        return true
    }

    private func registerInvokeShortcut() -> Bool {
        removeKeyEventTap()
        guard let shortcut = configuration.keyboardShortcut else { return true }
        if handlesKeyboardShortcutInEventTap, installKeyEventTap() {
            return true
        }

        let invokeStatus = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            EventHotKeyID(signature: signature, id: HotKey.invoke.rawValue),
            GetApplicationEventTarget(),
            0,
            &invokeHotKey
        )
        if invokeStatus != noErr {
            return false
        }
        return true
    }

    /// Reads keystrokes only while an opening delay needs the shortcut's
    /// original key events. It needs the Accessibility permission the mouse
    /// tap needs; without it the shortcut stays a hot key that opens at once.
    private func installKeyEventTap() -> Bool {
        guard accessibilityPermission.isAuthorized else { return false }
        let eventMask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let controller = Unmanaged<GlobalTriggerController>
                    .fromOpaque(context)
                    .takeUnretainedValue()
                return controller.interceptKeyEvent(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        keyEventTap = tap
        keyEventTapSource = source
        return true
    }

    private func removeKeyEventTap() {
        if let keyEventTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), keyEventTapSource, .commonModes)
        }
        if let keyEventTap { CFMachPortInvalidate(keyEventTap) }
        keyEventTap = nil
        keyEventTapSource = nil
    }

    func registerEscape() -> Bool {
        guard escapeHotKey == nil else { return true }
        return RegisterEventHotKey(
            UInt32(kVK_Escape),
            0,
            EventHotKeyID(signature: signature, id: HotKey.escape.rawValue),
            GetApplicationEventTarget(),
            0,
            &escapeHotKey
        ) == noErr
    }

    func unregisterEscape() {
        guard let escapeHotKey else { return }
        UnregisterEventHotKey(escapeHotKey)
        self.escapeHotKey = nil
    }

    func stop() {
        handHeldPressBack()
        handedBackButton = nil
        swallowedKeyCode = nil
        removeKeyEventTap()
        isRunning = false
        reconcileTrackpadTap()
        mouseInterceptionTimer?.invalidate()
        mouseInterceptionTimer = nil
        knownOtherMouseEventTapIDs = nil
        unregisterEscape()
        if let invokeHotKey { UnregisterEventHotKey(invokeHotKey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        mouseEventTap?.invalidate()
        invokeHotKey = nil
        eventHandler = nil
        mouseEventTap = nil
        keyboardShortcutRegistered = true
        mouseInterceptionAvailable = false
        mouseGestureOrigin = nil
        mouseGestureDidDrag = false
        isCapturingMouseButton = false
        mouseButtonCaptureHandler = nil
        capturedButtonAwaitingRelease = nil
    }

    deinit { stop() }

    private func handle(_ id: UInt32) {
        guard let hotKey = HotKey(rawValue: id) else { return }
        switch hotKey {
        case .invoke: onInvoke?()
        case .escape: onEscape?()
        }
    }
}
