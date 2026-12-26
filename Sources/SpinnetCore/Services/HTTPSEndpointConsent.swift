import Foundation

public extension CommandConfigurationField {
    static func httpsEndpointHost(_ value: JSONValue) -> String? {
        guard case .string(let text) = value, let url = URL(string: text.trimmingCharacters(in: .whitespaces)),
              url.query == nil, url.fragment == nil else { return nil }
        return HTTPSDestination.host(of: url)
    }
}

public extension CommandDeclaration {
    func configuredEndpointHosts(in input: JSONValue) -> [String] {
        guard case .object(let members) = input else { return [] }
        return configurationFields.filter { $0.kind == .httpsEndpoint }.compactMap { field in
            field.key.flatMap { members[$0] }.flatMap(CommandConfigurationField.httpsEndpointHost)
        }
    }
}

public extension PluginManifest {
    func configuredEndpointHosts(for command: CommandDeclaration, in input: JSONValue) -> [String] {
        guard case .object(let members) = input else { return [] }
        let settings = settingsFields.filter { $0.kind == .httpsEndpoint && $0.isUsed(by: members) }.compactMap { field in
            field.key.flatMap { members[$0] }.flatMap(CommandConfigurationField.httpsEndpointHost)
        }
        return command.configuredEndpointHosts(in: input) + settings
    }
}

public struct HTTPSEndpointConsent {
    public let manifest: PluginManifest
    public let newHosts: [String]

    public init(manifest: PluginManifest, inputs: [CommandID: JSONValue], grantStore: PluginCapabilityGrantStore) {
        self.manifest = manifest
        guard let declared = manifest.scope(for: .contactHTTPS) else {
            newHosts = []
            return
        }
        let known = manifest.contactableHTTPSHosts(in: grantStore)
        var hosts: [String] = []
        for command in manifest.commands where declared.commandIDs.contains(command.id) {
            guard let input = inputs[command.id] else { continue }
            for host in manifest.configuredEndpointHosts(for: command, in: input)
            where !known.contains(host) && !hosts.contains(host) {
                hosts.append(host)
            }
        }
        newHosts = hosts
    }

    public var disclosure: String {
        "\(manifest.name) will send its requests, including the text its Commands work on and any credential you entered, to "
            + newHosts.joined(separator: ", ") + ", which the Plugin did not declare."
    }

    /// Records the consent, or refuses the save when it was not given for
    /// every new host. Consent names hosts, not a yes: allowing one host must
    /// not carry over to another the endpoint was edited to afterwards.
    public func validate(allowedHosts: Set<String>) throws {
        guard !newHosts.isEmpty, manifest.scope(for: .contactHTTPS) != nil else { return }
        guard Set(newHosts).isSubset(of: allowedHosts) else {
            throw ConfigurationError.invalidAction(
                "Allow \(manifest.name) to contact \(newHosts.joined(separator: ", ")) before saving."
            )
        }
    }

    /// Adds the new hosts for this Plugin once `persisting` saved them. It
    /// must use the consents it is given and must not reenter the store.
    public func commit(allowedHosts: Set<String>, grantStore: PluginCapabilityGrantStore,
                       persisting: ([PluginConsent]) throws -> Void = { _ in }) throws {
        try validate(allowedHosts: allowedHosts)
        guard !newHosts.isEmpty else { return }
        try grantStore.addHTTPSHosts(newHosts, for: manifest, persisting: persisting)
    }
}
