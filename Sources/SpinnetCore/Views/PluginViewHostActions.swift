import Foundation

public struct PluginViewOrigin: Equatable {
    public let processIdentifier: Int32
    public let name: String?

    public init(processIdentifier: Int32, name: String?) {
        self.processIdentifier = processIdentifier
        self.name = name
    }
}

public enum PluginViewInsertionTarget: Equatable {
    case origin(PluginViewOrigin?)
    case shown(InsertionTargetCapture)
}

public enum PluginViewRepairRoute: Equatable {
    case pluginSettings
    case privacyAndPermissions

    public init?(_ failure: ActionFailure) {
        switch failure.category {
        case .capabilityDenied: self = .pluginSettings
        case .systemPermissionDenied: self = .privacyAndPermissions
        default: return nil
        }
    }

    public var guidance: String {
        switch self {
        case .pluginSettings: return "See this Plugin's settings and what it can access"
        case .privacyAndPermissions: return ActionUnavailableReason.systemPermissionDenied.description
        }
    }

    public var title: String {
        switch self {
        case .pluginSettings: return "Open Plugin Settings"
        case .privacyAndPermissions: return "Open Privacy & Permissions"
        }
    }
}

public final class PluginViewHostActions {
    public typealias Authorize = (PluginHostService, ActionConfiguration) throws -> Void

    private let authorize: Authorize
    private let manifest: (PluginID) -> PluginManifest?
    private let copyText: (String) throws -> Void
    private let openURLInApp: (URL, String) throws -> Void
    private let openURL: (URL) throws -> Void
    public typealias InsertText = (String, PluginViewInsertionTarget, @escaping (PluginHostServiceError?) -> Void) -> Void

    private let insertText: InsertText
    private let openPluginSettings: (PluginID) -> Void
    private let readSettings: (PluginManifest) -> [String: JSONValue]
    private let writeSettings: (PluginManifest, [String: JSONValue]) throws -> Void

    public init(authorize: @escaping Authorize,
                manifest: @escaping (PluginID) -> PluginManifest?,
                copyText: @escaping (String) throws -> Void,
                openURL: @escaping (URL) throws -> Void,
                openURLInApp: @escaping (URL, String) throws -> Void = { _, _ in throw PluginHostServiceError.unavailable("Opening links in an App") },
                insertText: @escaping InsertText,
                openPluginSettings: @escaping (PluginID) -> Void,
                readSettings: @escaping (PluginManifest) -> [String: JSONValue],
                writeSettings: @escaping (PluginManifest, [String: JSONValue]) throws -> Void) {
        self.authorize = authorize
        self.manifest = manifest
        self.copyText = copyText
        self.openURL = openURL
        self.openURLInApp = openURLInApp
        self.insertText = insertText
        self.openPluginSettings = openPluginSettings
        self.readSettings = readSettings
        self.writeSettings = writeSettings
    }

    public func perform(_ standard: PluginViewStandardAction, for action: ActionConfiguration,
                        origin: PluginViewOrigin?,
                        finished: @escaping (PluginHostServiceError?) -> Void = { _ in }) throws {
        try perform(standard, for: action, insertingInto: .origin(origin), finished: finished)
    }

    public func perform(_ standard: PluginViewStandardAction, for action: ActionConfiguration,
                        insertingInto target: PluginViewInsertionTarget,
                        finished: @escaping (PluginHostServiceError?) -> Void = { _ in }) throws {
        if let service = standard.service { try authorize(service, action) }
        switch standard {
        case .copyText(let text):
            try copyText(text)
        case .openURL(let link):
            try openURL(OpenableURL.validate(link))
        case .openURLInApp(let link, let app):
            try openURLInApp(OpenableURL.validate(link), app)
        case .insertText(let text):
            insertText(text, target, finished)
            return
        case .openPluginSettings:
            openPluginSettings(action.pluginID)
        }
        finished(nil)
    }

    public func failure(_ error: Error, for action: ActionConfiguration) -> ActionFailure {
        let serviceError = error as? PluginHostServiceError ?? .failed(error.localizedDescription)
        return ActionFailure(pluginID: action.pluginID, actionID: action.id,
                             category: serviceError.actionFailureCategory, message: serviceError.description)
    }

    public func value(of control: PluginViewSettingControl, pluginID: PluginID) -> JSONValue {
        guard let manifest = manifest(pluginID) else { return .null }
        return readSettings(manifest)[control.key] ?? .null
    }

    public func changeSetting(_ key: String, to value: JSONValue, pluginID: PluginID) throws -> PluginViewEvent {
        guard let manifest = manifest(pluginID) else {
            throw PluginHostServiceError.unavailable("The Plugin is no longer installed")
        }
        guard let field = manifest.settingsFields.first(where: { $0.key == key }), [.choice, .toggle].contains(field.kind),
              field.acceptsMemberValue(value) else {
            throw PluginHostServiceError.invalidInput("\(key) cannot hold that value")
        }
        var settings = readSettings(manifest)
        settings[key] = value
        try writeSettings(manifest, settings)
        return .settingChanged(key: key, value: value)
    }

    public func swapSettings(_ first: String, _ second: String, pluginID: PluginID) throws -> PluginViewEvent {
        guard let manifest = manifest(pluginID) else {
            throw PluginHostServiceError.unavailable("The Plugin is no longer installed")
        }
        guard first != second else { throw PluginHostServiceError.invalidInput("\(first) cannot swap with itself") }
        var settings = readSettings(manifest)
        let swapped = [first: settings[second] ?? .null, second: settings[first] ?? .null]
        for (key, value) in swapped {
            guard let field = manifest.settingsFields.first(where: { $0.key == key }),
                  field.kind == .choice, field.acceptsMemberValue(value) else {
                throw PluginHostServiceError.invalidInput("\(key) cannot hold that value")
            }
        }
        settings.merge(swapped) { $1 }
        try writeSettings(manifest, settings)
        return .settingsSwapped(first: first, second: second)
    }
}
