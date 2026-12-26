import Foundation

public enum CommandConfigurationFieldKind: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case text
    case multilineText = "multiline_text"
    case toggle
    case choice
    case application
    case file
    case folder
    case shortcut
    case keyboardShortcut = "keyboard_shortcut"
    case url
    case size
    case position
    case credential
    case httpsEndpoint = "https_endpoint"
    case orderedChoices = "ordered_choices"
    case list

    public var title: String {
        switch self {
        case .text: return "Text"
        case .multilineText: return "Multiline Text"
        case .toggle: return "Switch"
        case .choice: return "Choice"
        case .application: return "Application"
        case .file: return "File"
        case .folder: return "Folder"
        case .shortcut: return "Shortcut"
        case .keyboardShortcut: return "Keyboard Shortcut"
        case .url: return "URL"
        case .size: return "Size"
        case .position: return "Position"
        case .credential: return "Credential"
        case .httpsEndpoint: return "HTTPS Endpoint"
        case .orderedChoices: return "Ordered Choices"
        case .list: return "List"
        }
    }
}

public struct CommandConfigurationFieldCondition: Codable, Equatable, Hashable, Sendable {
    public let key: String
    public let values: [String]

    public init(key: String, values: [String]) {
        self.key = key
        self.values = values
    }
}

public struct CommandConfigurationField: Codable, Equatable, Hashable, Sendable {
    public let kind: CommandConfigurationFieldKind
    public let title: String?
    public let placeholder: String?
    public let choices: [String]
    public let choiceTitles: [String]
    public let key: String?
    public let usedWhen: CommandConfigurationFieldCondition?
    public let overridable: Bool
    public let group: String?
    public let columns: [ListFieldColumn]
    public let maxRows: Int?

    public init(
        kind: CommandConfigurationFieldKind,
        title: String? = nil,
        placeholder: String? = nil,
        choices: [String] = [],
        choiceTitles: [String] = [],
        key: String? = nil,
        usedWhen: CommandConfigurationFieldCondition? = nil,
        overridable: Bool = false,
        group: String? = nil,
        columns: [ListFieldColumn] = [],
        maxRows: Int? = nil
    ) {
        self.kind = kind
        self.title = title
        self.placeholder = placeholder
        self.choices = choices
        self.choiceTitles = choiceTitles
        self.key = key
        self.usedWhen = usedWhen
        self.overridable = overridable
        self.group = group
        self.columns = columns
        self.maxRows = maxRows
    }

    public func isUsed(by values: [String: JSONValue]) -> Bool {
        guard let usedWhen else { return true }
        switch values[usedWhen.key] {
        case .string(let chosen)?:
            return usedWhen.values.contains(chosen)
        case .array?:
            return values[usedWhen.key]?.strings?.contains(where: usedWhen.values.contains) ?? false
        default:
            return false
        }
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case title
        case placeholder
        case choices
        case choiceTitles = "choice_titles"
        case key
        case usedWhen = "used_when"
        case overridable
        case group
        case columns
        case maxRows = "max_rows"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            kind: container.decode(CommandConfigurationFieldKind.self, forKey: .kind),
            title: container.decodeIfPresent(String.self, forKey: .title),
            placeholder: container.decodeIfPresent(String.self, forKey: .placeholder),
            choices: container.decodeIfPresent([String].self, forKey: .choices) ?? [],
            choiceTitles: container.decodeIfPresent([String].self, forKey: .choiceTitles) ?? [],
            key: container.decodeIfPresent(String.self, forKey: .key),
            usedWhen: container.decodeIfPresent(CommandConfigurationFieldCondition.self, forKey: .usedWhen),
            overridable: container.decodeIfPresent(Bool.self, forKey: .overridable) ?? false,
            group: container.decodeIfPresent(String.self, forKey: .group),
            columns: container.decodeIfPresent([ListFieldColumn].self, forKey: .columns) ?? [],
            maxRows: container.decodeIfPresent(Int.self, forKey: .maxRows)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(placeholder, forKey: .placeholder)
        if !choices.isEmpty {
            try container.encode(choices, forKey: .choices)
        }
        if !choiceTitles.isEmpty {
            try container.encode(choiceTitles, forKey: .choiceTitles)
        }
        try container.encodeIfPresent(key, forKey: .key)
        try container.encodeIfPresent(usedWhen, forKey: .usedWhen)
        if overridable { try container.encode(true, forKey: .overridable) }
        try container.encodeIfPresent(group, forKey: .group)
        if !columns.isEmpty {
            try container.encode(columns, forKey: .columns)
        }
        try container.encodeIfPresent(maxRows, forKey: .maxRows)
    }

    public var displayTitle: String { title ?? kind.title }

    public func displayTitle(forChoice choice: String) -> String {
        guard let index = choices.firstIndex(of: choice), choiceTitles.indices.contains(index) else { return choice }
        return choiceTitles[index]
    }

    public func isValidInput(_ input: JSONValue) -> Bool {
        switch kind {
        case .size:
            return WindowAxisGrammar.accepts(input, allowsZero: false)
        case .position:
            return WindowAxisGrammar.accepts(input, allowsZero: true)
        default:
            return true
        }
    }

    public var inputRequirement: String? {
        switch kind {
        case .size:
            return "Enter a width and a height, each in points or as a percentage of the visible frame up to 100%, such as 800, 600 or 50%, 100%. Neither may be zero."
        case .position:
            return "Enter an x and a y from the visible frame's top-left, each in points or as a percentage up to 100%, such as 0, 0 or 25%, 10%."
        default:
            return nil
        }
    }
}

public extension CommandConfigurationField {
    func acceptsMemberValue(_ value: JSONValue) -> Bool {
        switch (kind, value) {
        case (.toggle, .bool): return true
        case (.choice, .string(let choice)): return choices.contains(choice)
        case (.credential, .string(let reference)): return PluginCredentialReference.isValid(reference)
        case (.httpsEndpoint, _): return Self.httpsEndpointHost(value) != nil
        case (.orderedChoices, _):
            guard let chosen = value.strings else { return false }
            return chosen.allSatisfy(choices.contains) && Set(chosen).count == chosen.count
        case (.list, _): return listProblem(value) == nil
        case (.toggle, _), (.choice, _), (.credential, _): return false
        case (_, .string): return true
        default: return false
        }
    }
}

/// The Window Position scripts parse the same grammar, so the two must agree.
private enum WindowAxisGrammar {
    static func accepts(_ input: JSONValue, allowsZero: Bool) -> Bool {
        guard case .string(let text) = input else { return false }
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { acceptsLength($0, allowsZero: allowsZero) }
    }

    private static func acceptsLength(_ part: Substring, allowsZero: Bool) -> Bool {
        var text = part.trimmingCharacters(in: .whitespaces)
        let isPercent = text.hasSuffix("%")
        if isPercent { text.removeLast() }
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(pieces.count),
              pieces.allSatisfy({ !$0.isEmpty && $0.allSatisfy { ("0"..."9").contains($0) } }),
              let value = Double(text), value.isFinite,
              allowsZero || value > 0 else { return false }
        return value <= (isPercent ? 100 : WindowRect.coordinateLimit)
    }
}

public extension CommandDeclaration {
    static let fieldSetKinds: Set<CommandConfigurationFieldKind> = [
        .text, .multilineText, .toggle, .choice, .file, .folder, .url, .credential, .httpsEndpoint
    ]

    static let settingsOnlyKinds: Set<CommandConfigurationFieldKind> = [.list]

    static let fieldSetOnlyKinds: Set<CommandConfigurationFieldKind> = [.credential, .httpsEndpoint]

    func acceptsConfigurationFieldsInput(_ input: JSONValue) -> Bool {
        guard !configurationFields.isEmpty else { return true }
        guard case .object(let values) = input,
              Set(values.keys) == Set(configurationFields.compactMap(\.key)) else { return false }
        return configurationFields.allSatisfy { field in
            guard let key = field.key, let value = values[key] else { return false }
            return field.acceptsMemberValue(value)
        }
    }
}
