import Foundation

/// One Capability the user agreed to, with what it reached when they did.
public struct PluginCapabilityGrant: Codable, Equatable, Hashable, Sendable {
    public let capability: PluginCapability
    /// The declared scope. Nil for a Capability declared without one.
    public let scope: PluginCapabilityScope?

    public init(_ capability: PluginCapability, scope: PluginCapabilityScope? = nil) {
        self.capability = capability
        self.scope = scope
    }
}

/// What the user agreed to when they installed a Plugin, or applied an update
/// that asks for more. It belongs to the Plugin, not to one version.
public struct PluginConsent: Codable, Equatable, Sendable {
    public let pluginID: PluginID
    public let grants: [PluginCapabilityGrant]
    /// Hosts the user added to its `contact_https` scope in a settings field,
    /// such as a self-hosted endpoint, which is their consent to them.
    public let addedHTTPSHosts: [String]

    public init(pluginID: PluginID, grants: [PluginCapabilityGrant] = [], addedHTTPSHosts: [String] = []) {
        self.pluginID = pluginID
        self.grants = grants
        self.addedHTTPSHosts = addedHTTPSHosts
    }

    /// Everything `manifest` declares.
    public init(to manifest: PluginManifest, addedHTTPSHosts: [String] = []) {
        self.init(pluginID: manifest.id,
                  grants: manifest.capabilities.map { PluginCapabilityGrant($0, scope: manifest.scope(for: $0)) },
                  addedHTTPSHosts: manifest.capabilities.contains(.contactHTTPS) ? addedHTTPSHosts : [])
    }

    private enum CodingKeys: String, CodingKey {
        case pluginID = "plugin_id"
        case grants = "capabilities"
        case addedHTTPSHosts = "added_https_hosts"
    }

    /// Skips a Capability that a later Spinnet wrote and this one does not
    /// know, so going back to this one keeps the rest.
    private struct Known: Decodable {
        let grant: PluginCapabilityGrant?
        init(from decoder: Decoder) throws { grant = try? PluginCapabilityGrant(from: decoder) }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(pluginID: try container.decode(PluginID.self, forKey: .pluginID),
                  grants: try container.decode([Known].self, forKey: .grants).compactMap(\.grant),
                  addedHTTPSHosts: try container.decodeIfPresent([String].self, forKey: .addedHTTPSHosts) ?? [])
    }

    /// Whether it includes everything `manifest` declares for `capability`. A
    /// host the user added themselves is one they agreed to.
    func covers(_ capability: PluginCapability, of manifest: PluginManifest) -> Bool {
        guard grants.contains(where: { $0.capability == capability }) else { return false }
        return (manifest.scope(for: capability)?.reach ?? []).allSatisfy { reach.contains(.scope(capability, $0)) }
    }

    var isEmpty: Bool { grants.isEmpty && addedHTTPSHosts.isEmpty }

    enum Reach: Hashable {
        case capability(PluginCapability)
        case scope(PluginCapability, PluginCapabilityScope.Reach)
    }

    /// Everything it allows, in parts that can be compared.
    var reach: Set<Reach> {
        var reach = Set(addedHTTPSHosts.map { Reach.scope(.contactHTTPS, .httpsHost($0)) })
        for grant in grants {
            reach.insert(.capability(grant.capability))
            reach.formUnion((grant.scope?.reach ?? []).map { .scope(grant.capability, $0) })
        }
        return reach
    }
}

/// What the user agreed to, for each Plugin. A Plugin may use a Capability
/// while this covers what its installed version declares for it, so a version
/// that asks for more needs the user's agreement first. It is kept apart
/// from the package, and forgotten when the Plugin is removed.
public final class PluginCapabilityGrantStore {
    private let lock = NSLock()
    private var consents: [PluginID: PluginConsent]
    private var changeObservers: [UUID: () -> Void] = [:]
    private var revocationObservers: [UUID: (PluginID) -> Void] = [:]

    public init(consents: [PluginConsent] = []) {
        self.consents = Dictionary(consents.map { ($0.pluginID, $0) }, uniquingKeysWith: { _, last in last })
    }

    public func observeChanges(_ observer: @escaping () -> Void) -> UUID {
        lock.lock(); defer { lock.unlock() }
        let token = UUID()
        changeObservers[token] = observer
        return token
    }

    public func removeChangeObserver(_ token: UUID) {
        lock.lock(); defer { lock.unlock() }
        changeObservers.removeValue(forKey: token)
    }

    /// Tells which Plugin may do less than before: one that was removed, whose
    /// new version asks for less, or that lost a host the user had added.
    /// Its running work stops.
    public func observeRevocation(_ observer: @escaping (PluginID) -> Void) -> UUID {
        lock.lock(); defer { lock.unlock() }
        let token = UUID()
        revocationObservers[token] = observer
        return token
    }

    public func removeRevocationObserver(_ token: UUID) {
        lock.lock(); defer { lock.unlock() }
        revocationObservers.removeValue(forKey: token)
    }

    // MARK: What a Plugin may use

    /// Whether the Plugin may use `capability` as `manifest` declares it.
    public func allows(_ capability: PluginCapability, in manifest: PluginManifest) -> Bool {
        guard manifest.capabilities.contains(capability) else { return false }
        lock.lock(); defer { lock.unlock() }
        return consents[manifest.id]?.covers(capability, of: manifest) == true
    }

    /// Whether `commandID` may use `capability`.
    public func allows(_ capability: PluginCapability, for commandID: CommandID, in manifest: PluginManifest) -> Bool {
        manifest.declares(capability, for: commandID) && allows(capability, in: manifest)
    }

    /// The Capabilities `manifest` declares that the user has not agreed to,
    /// or not with this reach: what they are asked for before it is installed,
    /// and what keeps an installed Plugin from running.
    public func missing(in manifest: PluginManifest) -> [PluginCapability] {
        lock.lock()
        let consent = consents[manifest.id]
        lock.unlock()
        return manifest.capabilities.filter { consent?.covers($0, of: manifest) != true }
    }

    // MARK: What the user agreed to

    public func consent(for pluginID: PluginID) -> PluginConsent? {
        lock.lock(); defer { lock.unlock() }
        return consents[pluginID]
    }

    /// Every Plugin's, in the order of their IDs, to be saved.
    public var allConsents: [PluginConsent] {
        lock.lock(); defer { lock.unlock() }
        return sorted(consents)
    }

    private func sorted(_ consents: [PluginID: PluginConsent]) -> [PluginConsent] {
        consents.values.sorted { $0.pluginID.rawValue < $1.pluginID.rawValue }
    }

    /// The user agreed to everything `manifest` declares, in place of what
    /// they agreed to for an earlier version. Hosts they added stay.
    public func agree(to manifest: PluginManifest) {
        change { $0[manifest.id] = PluginConsent(to: manifest, addedHTTPSHosts: $0[manifest.id]?.addedHTTPSHosts ?? []) }
    }

    /// Puts back what `consent(for:)` returned.
    public func restore(_ consent: PluginConsent?, for pluginID: PluginID) {
        change { $0[pluginID] = consent }
    }

    /// Forgets what the user agreed to for a Plugin. Installed again, it asks
    /// for everything: they agreed to a package that is no longer there.
    public func removeConsent(for pluginID: PluginID) {
        restore(nil, for: pluginID)
    }

    // MARK: Hosts the user added

    /// The hosts the user added to the `contact_https` scope `manifest`
    /// declares.
    public func addedHTTPSHosts(for manifest: PluginManifest) -> [String] {
        guard let declared = manifest.scope(for: .contactHTTPS) else { return [] }
        return (consent(for: manifest.id)?.addedHTTPSHosts ?? []).filter { !declared.httpsHosts.contains($0) }
    }

    /// Adds `hosts` once `persisting` saved them. It gets every Plugin's
    /// consent as it will be, and must not reenter this store.
    public func addHTTPSHosts(_ hosts: [String], for manifest: PluginManifest,
                              persisting: ([PluginConsent]) throws -> Void = { _ in }) throws {
        guard let declared = manifest.scope(for: .contactHTTPS) else { return }
        try change {
            let consent = $0[manifest.id] ?? PluginConsent(pluginID: manifest.id)
            var added = consent.addedHTTPSHosts
            for host in hosts.map({ $0.lowercased() }) where !added.contains(host) && !declared.httpsHosts.contains(host) {
                added.append(host)
            }
            $0[manifest.id] = PluginConsent(pluginID: manifest.id, grants: consent.grants, addedHTTPSHosts: added)
            try persisting(sorted($0))
        }
    }

    /// Takes back `hosts`, or every host the user added when it is nil, once
    /// `persisting` saved that. It gets the same as in `addHTTPSHosts`.
    public func removeAddedHTTPSHosts(_ hosts: [String]? = nil, for pluginID: PluginID,
                                      persisting: ([PluginConsent]) throws -> Void = { _ in }) rethrows {
        try change {
            guard let consent = $0[pluginID] else { return }
            let kept = hosts.map { hosts in consent.addedHTTPSHosts.filter { !hosts.contains($0) } } ?? []
            $0[pluginID] = PluginConsent(pluginID: pluginID, grants: consent.grants, addedHTTPSHosts: kept)
            try persisting(sorted($0.filter { !$0.value.isEmpty }))
        }
    }

    /// A consent that covers nothing, as of a Plugin that asks for nothing, is
    /// not kept. Observers run after the lock is released, those of a
    /// revocation first, and only when something changed.
    private func change(_ body: (inout [PluginID: PluginConsent]) throws -> Void) rethrows {
        lock.lock()
        var changed = consents
        do {
            try body(&changed)
        } catch {
            lock.unlock()
            throw error
        }
        changed = changed.filter { !$0.value.isEmpty }
        guard changed != consents else {
            lock.unlock()
            return
        }
        let narrowed = consents.values.filter { consent in
            let now = changed[consent.pluginID]
            return now != consent && !consent.reach.isSubset(of: now?.reach ?? [])
        }.map(\.pluginID)
        let revocations = Array(revocationObservers.values)
        let changes = Array(changeObservers.values)
        consents = changed
        lock.unlock()
        for pluginID in narrowed { revocations.forEach { $0(pluginID) } }
        changes.forEach { $0() }
    }
}

extension PluginCapabilityScope {
    /// One thing a scope reaches.
    enum Reach: Hashable {
        case dataType(String)
        case existingHostData
        case httpsHost(String)
        case scriptedApp(bundleID: String)
        case link(bundleID: String, DeepLinkTemplate)
        case toolOperation(tool: String, operation: String, kind: String)
    }

    /// Everything the scope reaches, which is what the user agrees to. Which
    /// Commands use it, the order it is written in and the name it gives an
    /// App change nothing of that.
    var reach: Set<Reach> {
        var reach = Set(httpsHosts.map(Reach.httpsHost))
        // The others that name data types can only name text.
        if [.readCurrentClipboard, .readClipboardHistory].contains(capability) { reach.formUnion(dataTypes.map(Reach.dataType)) }
        if includesExistingHostData { reach.insert(.existingHostData) }
        for app in externalApps {
            if app.scripting { reach.insert(.scriptedApp(bundleID: app.bundleID)) }
            reach.formUnion(app.deepLinkTemplates.map { .link(bundleID: app.bundleID, $0) })
        }
        for tool in reviewedTools {
            for operation in tool.operations {
                reach.formUnion(tool.kinds.map { .toolOperation(tool: tool.tool, operation: operation, kind: $0) })
            }
        }
        return reach
    }
}
