import Foundation

public struct DeepLinkTemplate: Codable, Equatable, Hashable, Sendable {
    public static let retiredScopeRefusal = ConfigurationError.invalidManifest(
        "deep_link_templates belong in an open_app_links scope, not in control_external_app")

    public let id: String
    public let url: String
    public let parameters: [Parameter]

    public struct Parameter: Codable, Equatable, Hashable, Sendable {
        public enum Kind: String, Codable, Equatable, Hashable, Sendable {
            case choice
            case text
        }

        public let key: String
        public let kind: Kind
        public let choices: [String]
        public let maxLength: Int?

        private enum CodingKeys: String, CodingKey {
            case key, kind, choices
            case maxLength = "max_length"
        }

        public init(key: String, kind: Kind, choices: [String] = [], maxLength: Int? = nil) {
            self.key = key
            self.kind = kind
            self.choices = choices
            self.maxLength = maxLength
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                key: try container.decode(String.self, forKey: .key),
                kind: try container.decode(Kind.self, forKey: .kind),
                choices: try container.decodeIfPresent([String].self, forKey: .choices) ?? [],
                maxLength: try container.decodeIfPresent(Int.self, forKey: .maxLength)
            )
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(key, forKey: .key)
            try container.encode(kind, forKey: .kind)
            if !choices.isEmpty { try container.encode(choices, forKey: .choices) }
            try container.encodeIfPresent(maxLength, forKey: .maxLength)
        }

        public var disclosure: String {
            switch kind {
            case .choice: return "\(key): " + choices.joined(separator: ", ")
            case .text: return "\(key): text, at most \(maxLength ?? 0) characters"
            }
        }
    }

    public init(id: String, url: String, parameters: [Parameter] = []) {
        self.id = id
        self.url = url
        self.parameters = parameters
    }

    private enum CodingKeys: String, CodingKey {
        case id, url, parameters
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            url: try container.decode(String.self, forKey: .url),
            parameters: try container.decodeIfPresent([Parameter].self, forKey: .parameters) ?? []
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(url, forKey: .url)
        if !parameters.isEmpty { try container.encode(parameters, forKey: .parameters) }
    }

    public var scheme: String {
        String(url.prefix { $0 != ":" }).lowercased()
    }

    public func link(with values: [String: JSONValue]) throws -> URL {
        guard Set(values.keys) == Set(parameters.map(\.key)) else {
            throw PluginHostServiceError.invalidInput(
                "Deep Link Template \(id) takes exactly: " + parameters.map(\.key).joined(separator: ", ")
            )
        }
        var link = url
        for parameter in parameters {
            guard case .string(let value)? = values[parameter.key] else {
                throw PluginHostServiceError.invalidInput("\(parameter.key) must be text")
            }
            let filled: String
            switch parameter.kind {
            case .choice:
                guard parameter.choices.contains(value) else {
                    throw PluginHostServiceError.invalidInput(
                        "\(parameter.key) must be one of " + parameter.choices.joined(separator: ", ")
                    )
                }
                filled = value
            case .text:
                guard !value.isEmpty, value.count <= parameter.maxLength ?? 0,
                      let encoded = value.addingPercentEncoding(withAllowedCharacters: Self.unreserved) else {
                    throw PluginHostServiceError.invalidInput(
                        "\(parameter.key) must be nonempty text of at most \(parameter.maxLength ?? 0) characters"
                    )
                }
                filled = encoded
            }
            link = link.replacingOccurrences(of: "{\(parameter.key)}", with: filled)
        }
        guard let result = URL(string: link) else {
            throw PluginHostServiceError.failed("The link for Deep Link Template \(id) could not be created")
        }
        return result
    }

    public var concreteLinks: Set<String>? {
        var links: Set<String> = [url]
        for parameter in parameters {
            guard parameter.kind == .choice else { return nil }
            links = Set(links.flatMap { link in
                parameter.choices.map { link.replacingOccurrences(of: "{\(parameter.key)}", with: $0) }
            })
        }
        return links
    }

    public static let maximumLength = 2048
    static let refusedSchemes: Set<String> = ["http", "https", "file", "ftp", "data", "javascript", "about", "blob"]
    static let unreserved = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    func validate() throws {
        func refuse(_ reason: String) -> ConfigurationError {
            .invalidManifest("Deep Link Template \(id) \(reason)")
        }
        guard !id.isEmpty, id.count <= 64, id.unicodeScalars.allSatisfy(Self.identifier.contains) else {
            throw ConfigurationError.invalidManifest("A Deep Link Template ID is 1 to 64 letters, digits, _ . or -")
        }
        guard !url.isEmpty, url.count <= Self.maximumLength,
              !url.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || $0.value < 0x20 }) else {
            throw refuse("must be a link of at most \(Self.maximumLength) characters without spaces")
        }
        guard let colon = url.firstIndex(of: ":"),
              url[..<colon].range(of: "^[A-Za-z][A-Za-z0-9+.-]*$", options: .regularExpression) != nil else {
            throw refuse("must start with its app's scheme")
        }
        guard !Self.refusedSchemes.contains(scheme) else {
            throw refuse("cannot open \(scheme) links; those have their own Host Services")
        }

        var keys = Set<String>()
        for parameter in parameters {
            guard keys.insert(parameter.key).inserted, !parameter.key.isEmpty, parameter.key.count <= 64,
                  parameter.key.unicodeScalars.allSatisfy(Self.identifier.contains) else {
                throw refuse("needs unique parameter keys of letters, digits, _ . or -")
            }
            switch parameter.kind {
            case .choice:
                guard !parameter.choices.isEmpty, Set(parameter.choices).count == parameter.choices.count,
                      parameter.choices.allSatisfy({ !$0.isEmpty && $0.count <= 64
                          && $0.unicodeScalars.allSatisfy(Self.unreserved.contains) }),
                      parameter.maxLength == nil else {
                    throw refuse("needs unique choices for \(parameter.key), each of letters, digits, - . _ or ~")
                }
            case .text:
                guard let maxLength = parameter.maxLength, (1...Self.maximumLength).contains(maxLength),
                      parameter.choices.isEmpty else {
                    throw refuse("needs a max_length from 1 to \(Self.maximumLength) for \(parameter.key)")
                }
            }
        }

        var used: [String] = []
        var rest = url[...]
        while let open = rest.firstIndex(where: { $0 == "{" || $0 == "}" }) {
            guard rest[open] == "{", let close = rest[open...].firstIndex(of: "}") else {
                throw refuse("has an unmatched brace")
            }
            used.append(String(rest[rest.index(after: open)..<close]))
            rest = rest[rest.index(after: close)...]
        }
        guard used.count == Set(used).count, Set(used) == keys else {
            throw refuse("must use each of its parameters exactly once, and no other placeholder")
        }

        // The scheme and the host are fixed: nothing before the path may be filled in.
        if let placeholder = url.firstIndex(of: "{") {
            let afterScheme = url[url.index(after: colon)...]
            var pathStart = afterScheme.startIndex
            if afterScheme.hasPrefix("//") {
                let authority = afterScheme.dropFirst(2)
                guard let end = authority.firstIndex(where: { "/?#".contains($0) }) else {
                    throw refuse("must keep its placeholders after the host")
                }
                pathStart = end
            }
            guard placeholder > pathStart else {
                throw refuse("must keep its placeholders after the host")
            }
        }
        guard URL(string: url.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")) != nil else {
            throw refuse("is not a valid link")
        }
    }

    private static let identifier = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-")
}

public struct DeepLink: Equatable, Hashable {
    public let bundleID: String
    public let applicationName: String
    public let url: URL

    public init(bundleID: String, applicationName: String, url: URL) {
        self.bundleID = bundleID
        self.applicationName = applicationName
        self.url = url
    }
}

public extension PluginManifest {
    func deepLinkRequest(for action: ActionConfiguration) throws -> PluginRuntimeHostServiceRequest {
        guard let id = action.deepLinkTemplate,
              let template = scope(for: .openAppLinks)?.externalApps
                  .flatMap(\.deepLinkTemplates).first(where: { $0.id == id }) else {
            throw PluginHostServiceError.capabilityScopeDenied(.openAppLinks)
        }
        var fields: [String: JSONValue] = ["template": .string(id)]
        if !template.parameters.isEmpty {
            guard case .object(let values) = action.input else {
                throw PluginHostServiceError.invalidInput("\(title(of: action)) needs its configured values")
            }
            let keys = Set(template.parameters.map(\.key))
            fields["parameters"] = .object(values.filter { keys.contains($0.key) })
        }
        return PluginRuntimeHostServiceRequest(invocationID: UUID().uuidString, actionID: action.id,
                                               service: .openDeepLink, input: .object(fields))
    }
}

public extension PluginCapabilityScope {
    func deepLink(template id: String, parameters: [String: JSONValue]) throws -> DeepLink {
        guard let app = externalApps.first(where: { $0.deepLinkTemplates.contains { $0.id == id } }),
              let template = app.deepLinkTemplates.first(where: { $0.id == id }) else {
            throw PluginHostServiceError.capabilityScopeDenied(capability)
        }
        return DeepLink(bundleID: app.bundleID, applicationName: app.displayName,
                        url: try template.link(with: parameters))
    }
}
