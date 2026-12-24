import Foundation

/// Concrete scope displayed by the Host. Scope equality is part of a grant,
/// so changing a target or data category invalidates the old decision.
public struct PluginCapabilityScope: Codable, Equatable, Hashable, Sendable {
    public let capability: PluginCapability
    public let commandIDs: [CommandID]
    public let dataTypes: [String]
    public let includesExistingHostData: Bool
    public let httpsHosts: [String]
    public let externalApps: [ExternalAppScope]
    public let reviewedTools: [ReviewedToolScope]

    public struct ReviewedToolScope: Codable, Equatable, Hashable, Sendable {
        public let tool: String
        public let operations: [String]
        public let kinds: [String]
        public init(tool: String, operations: [String], kinds: [String]) {
            self.tool = tool; self.operations = operations; self.kinds = kinds
        }
    }
    /// Hosts the user added to a `contact_https` scope in a Configuration
    /// Sheet, such as a self-hosted endpoint. Only the Host records them, so a
    /// manifest that declares any is rejected; they persist with the grant and
    /// are forgotten when the declared part of the scope changes.
    public let consentedHTTPSHosts: [String]

    private enum CodingKeys: String, CodingKey {
        case capability
        case commandIDs = "command_ids"
        case dataTypes = "data_types"
        case includesExistingHostData = "includes_existing_host_data"
        case httpsHosts = "https_hosts"
        case externalApps = "external_apps"
        case reviewedTools = "reviewed_tools"
        case consentedHTTPSHosts = "consented_https_hosts"
    }

    /// One External App reached by App Scripts or Deep Link Templates.
    public struct ExternalAppScope: Codable, Equatable, Hashable, Sendable {
        public let bundleID: String
        /// The declared name for disclosure.
        public let name: String?
        public let scripting: Bool
        public let deepLinkTemplates: [DeepLinkTemplate]

        private enum CodingKeys: String, CodingKey {
            case bundleID = "bundle_id"
            case name
            case scripting
            case retired = "operation_families"
            case deepLinkTemplates = "deep_link_templates"
        }

        public init(bundleID: String, name: String? = nil, scripting: Bool = false,
                    deepLinkTemplates: [DeepLinkTemplate] = []) {
            self.bundleID = AppScriptDeclaration.canonicalBundleID(bundleID)
            self.name = name
            self.scripting = scripting
            self.deepLinkTemplates = deepLinkTemplates
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            guard !container.contains(.retired) else {
                throw AppScriptDeclaration.retiredScopeRefusal
            }
            self.init(
                bundleID: try container.decode(String.self, forKey: .bundleID),
                name: try container.decodeIfPresent(String.self, forKey: .name),
                scripting: container.contains(.scripting) ? try container.decode(Bool.self, forKey: .scripting) : false,
                deepLinkTemplates: try container.decodeIfPresent([DeepLinkTemplate].self, forKey: .deepLinkTemplates) ?? []
            )
        }

        /// Persist the declared authority.
        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(bundleID, forKey: .bundleID)
            try container.encodeIfPresent(name, forKey: .name)
            if scripting { try container.encode(true, forKey: .scripting) }
            if !deepLinkTemplates.isEmpty { try container.encode(deepLinkTemplates, forKey: .deepLinkTemplates) }
        }

        public var displayName: String {
            name ?? bundleID
        }
    }

    public init(capability: PluginCapability, commandIDs: [CommandID], dataTypes: [String] = [],
                includesExistingHostData: Bool = false, httpsHosts: [String] = [],
                externalApps: [ExternalAppScope] = [], reviewedTools: [ReviewedToolScope] = [], consentedHTTPSHosts: [String] = []) {
        self.capability = capability
        self.commandIDs = commandIDs
        self.dataTypes = dataTypes
        self.includesExistingHostData = includesExistingHostData
        self.httpsHosts = httpsHosts
        self.externalApps = externalApps
        self.reviewedTools = reviewedTools
        self.consentedHTTPSHosts = consentedHTTPSHosts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            capability: try container.decode(PluginCapability.self, forKey: .capability),
            commandIDs: try container.decode([CommandID].self, forKey: .commandIDs),
            dataTypes: try container.decode([String].self, forKey: .dataTypes),
            includesExistingHostData: try container.decode(Bool.self, forKey: .includesExistingHostData),
            httpsHosts: try container.decode([String].self, forKey: .httpsHosts),
            externalApps: try container.decode([ExternalAppScope].self, forKey: .externalApps),
            reviewedTools: try container.decodeIfPresent([ReviewedToolScope].self, forKey: .reviewedTools) ?? [],
            consentedHTTPSHosts: try container.decodeIfPresent([String].self, forKey: .consentedHTTPSHosts) ?? []
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(capability, forKey: .capability)
        try container.encode(commandIDs, forKey: .commandIDs)
        try container.encode(dataTypes, forKey: .dataTypes)
        try container.encode(includesExistingHostData, forKey: .includesExistingHostData)
        try container.encode(httpsHosts, forKey: .httpsHosts)
        try container.encode(externalApps, forKey: .externalApps)
        if !reviewedTools.isEmpty { try container.encode(reviewedTools, forKey: .reviewedTools) }
        if !consentedHTTPSHosts.isEmpty {
            try container.encode(consentedHTTPSHosts, forKey: .consentedHTTPSHosts)
        }
    }

    /// The scope as the manifest declares it, without hosts the user added.
    public var declaredPart: PluginCapabilityScope {
        withConsentedHTTPSHosts([])
    }

    public func withConsentedHTTPSHosts(_ hosts: [String]) -> PluginCapabilityScope {
        PluginCapabilityScope(capability: capability, commandIDs: commandIDs, dataTypes: dataTypes,
                              includesExistingHostData: includesExistingHostData, httpsHosts: httpsHosts,
                              externalApps: externalApps, reviewedTools: reviewedTools, consentedHTTPSHosts: hosts)
    }

    /// Every host a request may reach: the declared ones, then the ones the
    /// user added.
    public var contactableHTTPSHosts: [String] {
        httpsHosts + consentedHTTPSHosts.filter { !httpsHosts.contains($0) }
    }
}

public extension PluginManifest {
    func scope(for capability: PluginCapability) -> PluginCapabilityScope? {
        capabilityScopes.first { $0.capability == capability }
    }

    /// Every host this Plugin's requests and pictures may reach: the hosts
    /// it declares for `contact_https`, then `consentedHosts`, the ones the
    /// user added. None when it declares no `contact_https`.
    func contactableHTTPSHosts(consentedHosts: [String]) -> [String] {
        scope(for: .contactHTTPS)?.withConsentedHTTPSHosts(consentedHosts).contactableHTTPSHosts ?? []
    }

    /// The same, with the hosts the user added as `grantStore` keeps them now.
    func contactableHTTPSHosts(in grantStore: PluginCapabilityGrantStore) -> [String] {
        guard let declared = scope(for: .contactHTTPS) else { return [] }
        return contactableHTTPSHosts(consentedHosts: grantStore.consentedHTTPSHosts(
            for: id, pluginVersion: version, declaredScope: declared))
    }

    /// Why a request or picture of this Plugin's that names `host` is not
    /// sent while the grant stands: the user has not allowed that host.
    func refusalToContact(_ host: String) -> String {
        "\(name) may not contact \(host) until it is allowed in its Plugin Settings"
    }
}
