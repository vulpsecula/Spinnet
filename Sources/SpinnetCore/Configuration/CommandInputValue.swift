import Foundation

public extension HostCommand {
    /// The object members that hold this Host Command's value. A string input
    /// is the value itself. Empty for Host Commands whose input carries no
    /// single value.
    var valueKeys: [String] {
        switch self {
        case .openURL: return ["url"]
        case .openApplication: return ["application"]
        case .openFile, .openFolder: return ["path"]
        case .invokeService, .invokeShortcut: return ["name"]
        case .copyText: return ["text"]
        case .invokeKeyboardShortcut, .pasteText, .cutText, .captureArea, .captureFullScreen, .captureWindow:
            return []
        }
    }
}

/// How a configured Command input reads as the text of its configuration
/// field, and how edited text is written back. Existing Actions may use an
/// object input with extra members (for example, a Shortcut payload); a
/// field edit replaces only the member the field represents.
public enum CommandInputValue {
    /// The members a toggle field's object input may hold its value in.
    public static let toggleKeys = ["enabled", "value", "checked"]

    /// The object members that hold a field's value, in the order they are
    /// read. Empty when the field's value is the whole input. A Command naming
    /// the catalogue ID `hostServiceID` configures that operation's primary
    /// member; a script reads its own.
    public static func valueKeys(for kind: CommandConfigurationFieldKind, hostServiceID: String?) -> [String] {
        switch kind {
        case .toggle: return toggleKeys
        case .keyboardShortcut, .size, .position, .credential, .httpsEndpoint, .orderedChoices, .list:
            return []
        case .application, .file, .folder, .url, .shortcut, .text, .multilineText, .choice:
            if let primary = hostServiceID.flatMap(HostServiceCatalogue.operation)?.primaryMember { return [primary] }
        }
        switch kind {
        case .application: return ["path", "bundle_id"]
        case .file, .folder: return ["path"]
        case .url: return ["url"]
        case .shortcut: return ["name"]
        case .choice: return ["value", "choice", "name"]
        default: return ["value"]
        }
    }

    /// The text a field shows for `value`.
    public static func presentation(
        of value: JSONValue,
        field: CommandConfigurationField?,
        hostServiceID: String?
    ) -> String {
        guard let field else { return encodedValue(for: value) }
        if field.kind == .toggle {
            return isOn(value).map { $0 ? "true" : "false" } ?? encodedValue(for: value)
        }
        let keys = valueKeys(for: field.kind, hostServiceID: hostServiceID)
        return stringMember(in: value, keys: keys) ?? encodedValue(for: value)
    }

    /// The input `text` stands for, keeping `original`'s other members.
    public static func resolve(
        text: String,
        field: CommandConfigurationField?,
        hostServiceID: String?,
        original: JSONValue?
    ) -> JSONValue {
        if let original, text == presentation(of: original, field: field, hostServiceID: hostServiceID) {
            return original
        }
        guard let field else { return decodeOrString(text) }
        switch field.kind {
        case .application, .file, .folder, .url, .shortcut, .text, .multilineText, .choice:
            return replacingMember(
                in: original, keys: valueKeys(for: field.kind, hostServiceID: hostServiceID), with: .string(text)
            )
        case .toggle:
            let enabled = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
            return replacingMember(in: original, keys: toggleKeys, with: .bool(enabled))
        case .keyboardShortcut:
            return decodeOrString(text)
        case .size, .position:
            // Kept as typed; the Host checks the grammar when the sheet saves.
            return .string(text)
        case .credential, .httpsEndpoint, .orderedChoices, .list:
            // Only members of a field set, never a lone field.
            return .string(text)
        }
    }

    /// A toggle input's state: a Boolean, "true" or "false", or an object
    /// whose first toggle member is a Boolean. Nil for anything else.
    public static func isOn(_ value: JSONValue) -> Bool? {
        switch value {
        case .bool(let enabled): return enabled
        case .string(let text):
            switch text.lowercased() {
            case "true": return true
            case "false": return false
            default: return nil
            }
        case .object(let values):
            for key in toggleKeys {
                if case .bool(let enabled) = values[key] { return enabled }
            }
            return nil
        default: return nil
        }
    }

    /// The first string member of `value` among `keys`, or `value` itself
    /// when it is a string.
    public static func string(in value: JSONValue, keys: [String]) -> String? {
        if case .string(let text) = value { return text }
        return stringMember(in: value, keys: keys)
    }

    private static func encodedValue(for value: JSONValue) -> String {
        if case .string(let value) = value { return value }
        guard let data = try? JSONEncoder().encode(value) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func decodeOrString(_ text: String) -> JSONValue {
        guard let data = text.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return .string(text)
        }
        return value
    }

    private static func stringMember(in value: JSONValue, keys: [String]) -> String? {
        guard case .object(let values) = value else { return nil }
        for key in keys {
            if case .string(let member) = values[key] { return member }
        }
        return nil
    }

    /// `original` with its first member among `keys` set to `member`, or
    /// `member` alone when `original` has none of them.
    private static func replacingMember(in original: JSONValue?, keys: [String], with member: JSONValue) -> JSONValue {
        guard case .object(var values) = original,
              let key = keys.first(where: { values[$0] != nil }) else { return member }
        values[key] = member
        return .object(values)
    }
}
