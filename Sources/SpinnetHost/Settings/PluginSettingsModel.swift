import Combine
import Foundation
import SpinnetCore

/// One Plugin's settings as its sheet edits them. There is no Save: a value
/// the Plugin can use is stored as soon as it is chosen or its typing pauses,
/// and ⌘Z takes it back. One it cannot use yet stays in its field, with what
/// is wrong or what to allow under it, while the last good one stays in use.
/// Typed secrets go to the credential store, never into settings.
final class PluginSettingsModel: ObservableObject {
    let manifest: PluginManifest
    let history = SettingsUndoHistory()
    /// What the Plugin uses now.
    @Published private(set) var values: [String: JSONValue]
    /// What fields show that is not in use yet, by setting.
    @Published private(set) var drafts: [String: JSONValue] = [:]
    /// The same for credential fields, by credential reference.
    @Published private(set) var secretDrafts: [String: String] = [:]
    /// Drafts whose typing paused or ended, so what is wrong can be said.
    @Published private var settled: Set<String> = []
    /// Why a value could not be stored, by setting or credential reference.
    @Published private var failures: [String: String] = [:]

    /// Secrets read back from the credential store, by reference.
    private var storedSecrets: [String: String] = [:]
    private let store: PluginSettingsStore
    private let credentialStore: PluginCredentialStore?
    private let approveConsent: (HTTPSEndpointConsent, Set<String>) throws -> Void
    private let forgetConsent: ([String]) throws -> Void
    private let consent: ([String: JSONValue]) -> HTTPSEndpointConsent
    private let onSaved: () -> Void

    init(
        manifest: PluginManifest,
        store: PluginSettingsStore,
        credentialStore: PluginCredentialStore?,
        approveConsent: @escaping (HTTPSEndpointConsent, Set<String>) throws -> Void,
        forgetConsent: @escaping ([String]) throws -> Void = { _ in },
        consent: @escaping ([String: JSONValue]) -> HTTPSEndpointConsent,
        onSaved: @escaping () -> Void
    ) {
        self.manifest = manifest
        self.store = store
        self.credentialStore = credentialStore
        self.approveConsent = approveConsent
        self.forgetConsent = forgetConsent
        self.consent = consent
        self.onSaved = onSaved
        values = manifest.resolvedSettings(stored: store.values(for: manifest.id))
    }

    /// Starts over from what is stored, once the Plugin's data was cleared or
    /// came back.
    func reload() {
        history.clear()
        drafts = [:]
        secretDrafts = [:]
        settled = []
        failures = [:]
        storedSecrets = [:]
        values = manifest.resolvedSettings(stored: store.values(for: manifest.id))
    }

    // MARK: Values

    func field(_ key: String) -> CommandConfigurationField? { manifest.settingsFields.first { $0.key == key } }

    /// What the field shows.
    func shown(_ key: String) -> JSONValue? { drafts[key] ?? values[key] }

    func text(_ key: String) -> String {
        guard case .string(let text)? = shown(key) else { return "" }
        return text
    }

    /// Typing: nothing is stored until it pauses or ends.
    func type(_ text: String, for key: String) {
        settled.remove(key)
        failures[key] = nil
        drafts[key] = values[key] == .string(text) ? nil : .string(text)
    }

    /// The typing paused.
    func settle(_ key: String) {
        guard let draft = drafts[key] else { return }
        settled.insert(key)
        take(draft, for: key, tag: key)
    }

    /// The typing ended: what comes next is a change of its own.
    func endEditing(_ key: String) {
        settle(key)
        history.seal()
    }

    /// A choice, a switch, an order: stored at once. Changes in a row with
    /// one tag are taken back together.
    func set(_ value: JSONValue, for key: String, tag: String? = nil) {
        guard value != values[key] || drafts[key] != nil else { return }
        settled.insert(key)
        take(value, for: key, tag: tag)
    }

    private func take(_ value: JSONValue, for key: String, tag: String?) {
        guard let field = field(key) else { return }
        drafts[key] = value
        failures[key] = nil
        guard field.acceptsMemberValue(value), newHosts(for: key).isEmpty else { return }
        store(value, for: key, tag: tag)
    }

    private func store(_ value: JSONValue, for key: String, tag: String?, allowing hosts: [String] = []) {
        let hadValues = store.hasValues(for: manifest.id)
        let old = store.values(for: manifest.id)[key]
        guard write(value, for: key, allowing: hosts) else { return }
        history.record(tag: tag, undo: { [weak self] in
            guard let self, self.write(old, for: key, forgetsAll: !hadValues) else { return }
            guard !hosts.isEmpty else { return }
            do { try self.forgetConsent(hosts) } catch { self.failures[key] = localizedFailure(error) }
        }, redo: { [weak self] in _ = self?.write(value, for: key, allowing: hosts) })
    }

    /// Stores one value, or its absence. A failure keeps it in its field.
    private func write(_ value: JSONValue?, for key: String, allowing hosts: [String] = [], forgetsAll: Bool = false) -> Bool {
        let previous = store.hasValues(for: manifest.id) ? store.values(for: manifest.id) : nil
        var next = previous ?? [:]
        next[key] = value
        do {
            var proposed = values
            proposed[key] = value
            try ConfigurationSave.perform(
                pluginID: manifest.id, secrets: [:], credentialStore: credentialStore,
                consent: hosts.isEmpty ? nil : consent(proposed), allowedHosts: Set(hosts),
                values: .init(write: { try self.store.restoreValues(next.isEmpty && forgetsAll ? nil : next, for: self.manifest.id) },
                              restore: { try self.store.restoreValues(previous, for: self.manifest.id) }),
                commitConsent: approveConsent
            )
        } catch {
            failures[key] = localizedFailure(error)
            if let value { drafts[key] = value }
            return false
        }
        drafts[key] = nil
        failures[key] = nil
        values = manifest.resolvedSettings(stored: store.values(for: manifest.id))
        onSaved()
        return true
    }

    // MARK: Addresses the Plugin did not declare

    /// The host of the field's address when the Plugin may not contact it yet.
    private func newHosts(for key: String) -> [String] {
        guard field(key)?.kind == .httpsEndpoint, let value = shown(key),
              let host = CommandConfigurationField.httpsEndpointHost(value) else { return [] }
        var proposed = values
        proposed[key] = value
        return consent(proposed).newHosts.filter { $0 == host }
    }

    /// The host to ask about under the field.
    func hostToAllow(for key: String) -> String? {
        guard drafts[key] == nil || settled.contains(key), failures[key] == nil else { return nil }
        return newHosts(for: key).first
    }

    /// Allows the host and puts the address to use.
    func allowHost(for key: String) {
        let hosts = newHosts(for: key)
        guard let value = shown(key), !hosts.isEmpty else { return }
        store(value, for: key, tag: nil, allowing: hosts)
        history.seal()
    }

    // MARK: Secrets

    func hasStoredSecret(_ reference: String) -> Bool {
        credentialStore?.hasSecret(for: manifest.id, reference: reference) ?? false
    }

    /// The secret as the sheet shows it: what the user has typed, or the one
    /// already stored. The sheet reads back what it stored so a key can be
    /// checked and corrected instead of only replaced; a Plugin still never
    /// sees it. Each stored secret is read once, not on every redraw.
    func secret(for reference: String) -> String { secretDrafts[reference] ?? storedSecret(reference) }

    private func storedSecret(_ reference: String) -> String {
        if let read = storedSecrets[reference] { return read }
        let stored = ((try? credentialStore?.secret(for: manifest.id, reference: reference)) ?? nil) ?? ""
        storedSecrets[reference] = stored
        return stored
    }

    /// Typing: a key is stored once it is complete, not letter by letter.
    func typeSecret(_ secret: String, for reference: String) {
        failures[reference] = nil
        secretDrafts[reference] = secret == storedSecret(reference) ? nil : secret
    }

    /// The typing ended. An emptied field removes the key.
    func endEditingSecret(_ reference: String) {
        guard let typed = secretDrafts[reference] else { return }
        guard typed.isEmpty || PluginCredentialReference.isValidSecret(typed) else {
            failures[reference] = localized("A credential must be one line of at most 4096 characters.")
            return
        }
        let old = storedSecret(reference)
        guard writeSecret(typed, for: reference) else { return }
        history.seal()
        history.record(undo: { [weak self] in _ = self?.writeSecret(old, for: reference) },
                       redo: { [weak self] in _ = self?.writeSecret(typed, for: reference) })
        history.seal()
    }

    private func writeSecret(_ secret: String, for reference: String) -> Bool {
        do {
            guard let credentialStore else {
                throw ConfigurationError.invalidAction(localized("Credentials cannot be stored in this session"))
            }
            if secret.isEmpty { try credentialStore.removeSecret(for: manifest.id, reference: reference) }
            else { try credentialStore.setSecret(secret, for: manifest.id, reference: reference) }
        } catch {
            failures[reference] = localizedFailure(error)
            secretDrafts[reference] = secret
            return false
        }
        storedSecrets[reference] = secret
        secretDrafts[reference] = nil
        failures[reference] = nil
        onSaved()
        return true
    }

    // MARK: What is wrong

    /// What is wrong with what the field shows, under it. An address being
    /// typed is not wrong while it can still become one.
    func problem(for field: CommandConfigurationField) -> String? {
        guard let key = field.key else { return nil }
        if field.kind == .credential { return failures[text(key)] }
        if let failure = failures[key] { return failure }
        guard let draft = drafts[key], !field.acceptsMemberValue(draft) else { return nil }
        switch field.kind {
        case .httpsEndpoint:
            let scheme = "https://", typed = text(key).lowercased()
            let hasScheme = typed.hasPrefix(scheme)
            guard settled.contains(key) || !(hasScheme || scheme.hasPrefix(typed)) else { return nil }
            let inUse = values[key].flatMap(CommandConfigurationField.httpsEndpointHost)
            switch (hasScheme, inUse) {
            case (false, let host?): return localized("Start with https. \(host) stays in use.")
            case (false, nil): return localized("Start with https.")
            case (true, let host?): return localized("This is not a complete address. \(host) stays in use.")
            case (true, nil): return localized("This is not a complete address.")
            }
        case .list: return field.listProblem(draft)
        default: return settled.contains(key) ? localized("\(field.displayTitle) is not one of its offered values.") : nil
        }
    }

    /// The settings in use that still need a value, a typed secret counting
    /// as one. The Plugin's Menu Items wait until this is empty.
    var missingFields: [CommandConfigurationField] {
        manifest.missingSettings(in: values, hasSecret: { reference in
            !(secretDrafts[reference] ?? "").isEmpty || hasStoredSecret(reference)
        }).filter { field in field.key.map { drafts[$0] == nil } ?? true }
    }

    /// Ends every edit and names the first setting that still cannot be used
    /// as its field shows it; nil once everything shown is in use.
    func finish() -> String? {
        for key in drafts.keys { settle(key) }
        for reference in secretDrafts.keys { endEditingSecret(reference) }
        history.seal()
        return manifest.settingsFields.first { field in
            guard let key = field.key, field.isUsed(by: values) else { return false }
            return drafts[key] != nil || field.kind == .credential && secretDrafts[text(key)] != nil
        }?.key
    }

    // MARK: The parts of the sheet

    struct Section {
        enum Content {
            case fields([CommandConfigurationField])
            /// The choices of one setting, each with the settings only it uses.
            case choices(CommandConfigurationField, uses: [String: [CommandConfigurationField]])
            case rows(CommandConfigurationField)
        }
        let title: String?
        let content: Content
    }

    /// The settings in use: plain ones under the Plugin's own headings, those
    /// with none first, then the lists the user orders.
    var sections: [Section] {
        let used = manifest.settingsFields.filter { $0.isUsed(by: values) }
        let ordered = used.filter { $0.kind == .orderedChoices }
        func owner(of field: CommandConfigurationField) -> (key: String, choice: String)? {
            guard let condition = field.usedWhen, condition.values.count == 1,
                  ordered.contains(where: { $0.key == condition.key }) else { return nil }
            return (condition.key, condition.values[0])
        }
        var groups: [(name: String?, fields: [CommandConfigurationField])] = []
        var lists: [Section] = []
        for field in used where owner(of: field) == nil {
            switch field.kind {
            case .orderedChoices:
                let own = used.filter { owner(of: $0)?.key == field.key }
                let uses = Dictionary(grouping: own, by: { owner(of: $0)!.choice }).mapValues { fields in
                    fields.filter { $0.kind == .credential } + fields.filter { $0.kind != .credential }
                }
                lists.append(Section(title: field.displayTitle, content: .choices(field, uses: uses)))
            case .list:
                lists.append(Section(title: field.displayTitle, content: .rows(field)))
            default:
                if let index = groups.firstIndex(where: { $0.name == field.group }) { groups[index].fields.append(field) }
                else { groups.append((field.group, [field])) }
            }
        }
        let plain = groups.filter { $0.name == nil } + groups.filter { $0.name != nil }
        return plain.map { Section(title: $0.name, content: .fields($0.fields)) } + lists
    }

    // MARK: Ordered choices

    /// The choices an `ordered_choices` setting holds, in order.
    func orderedChoices(for key: String) -> [String] { values[key]?.strings ?? [] }

    /// Turns a choice on, as the last one, or off.
    func setChoice(_ choice: String, enabled: Bool, for key: String) {
        var chosen = orderedChoices(for: key).filter { $0 != choice }
        if enabled { chosen.append(choice) }
        set(.array(chosen.map(JSONValue.string)), for: key)
    }

    /// Moves a chosen choice to a place within the chosen ones.
    func moveChoice(_ choice: String, to place: Int, for key: String, tag: String? = nil) {
        var chosen = orderedChoices(for: key)
        guard let index = chosen.firstIndex(of: choice), chosen.indices.contains(place), index != place else { return }
        chosen.insert(chosen.remove(at: index), at: place)
        set(.array(chosen.map(JSONValue.string)), for: key, tag: tag)
    }

    // MARK: Rows

    /// The rows a `list` setting shows, in order, each cell by column key.
    func rows(for key: String) -> [[String: String]] {
        guard case .array(let rows)? = shown(key) else { return [] }
        return rows.map { row in
            guard case .object(let cells) = row else { return [:] }
            return cells.compactMapValues { if case .string(let text) = $0 { return text }; return nil }
        }
    }

    /// Changes one row, or adds it when `index` is one past the last.
    func setRow(_ cells: [String: String], at index: Int, in key: String) {
        var rows = rows(for: key)
        guard rows.indices.contains(index) || index == rows.count else { return }
        if index == rows.count { rows.append(cells) } else { rows[index].merge(cells) { $1 } }
        setRows(rows, for: key)
    }

    func removeRow(at index: Int, from key: String) {
        var rows = rows(for: key)
        guard rows.indices.contains(index) else { return }
        rows.remove(at: index)
        setRows(rows, for: key)
    }

    func moveRow(at index: Int, to place: Int, in key: String, tag: String? = nil) {
        var rows = rows(for: key)
        guard rows.indices.contains(index), rows.indices.contains(place), index != place else { return }
        rows.insert(rows.remove(at: index), at: place)
        setRows(rows, for: key, tag: tag)
    }

    private func setRows(_ rows: [[String: String]], for key: String, tag: String? = nil) {
        set(.array(rows.map { .object($0.mapValues(JSONValue.string)) }), for: key, tag: tag)
    }
}
