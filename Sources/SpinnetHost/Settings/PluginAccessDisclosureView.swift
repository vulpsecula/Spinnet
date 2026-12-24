import AppKit
import SpinnetCore

final class PluginAccessDisclosureView: PluginSheetStack {
    private let manifest: PluginManifest
    private let commandIDs: Set<CommandID>?
    private let inputs: [CommandID: JSONValue]
    private let setDecision: (PluginCapabilityGrantDecision, PluginID, String, PluginCapability) -> Void
    private let showsDecisions: Bool
    private let details: [PluginConsentGroup: PluginSheetParagraph]
    private var decisionRows: [PluginCapability: DecisionRow] = [:]

    init(manifest: PluginManifest, grants: [PluginCapabilityGrant] = [], commandIDs: Set<CommandID>? = nil,
         inputs: [CommandID: JSONValue] = [:], consentedHTTPSHosts: [String] = [], showsDecisions: Bool = true,
         setDecision: @escaping (PluginCapabilityGrantDecision, PluginID, String, PluginCapability) -> Void = { _, _, _, _ in }) {
        self.manifest = manifest
        self.commandIDs = commandIDs
        self.inputs = inputs
        self.setDecision = setDecision
        self.showsDecisions = showsDecisions
        details = Dictionary(uniqueKeysWithValues: PluginConsentGroup.allCases.map {
            ($0, PluginSheetParagraph("", typography: .caption))
        })
        super.init(spacing: 12, padding: Self.disclosurePadding, fill: Self.disclosureFill, radius: 12)

        let disclosure = PluginPermissionDisclosure(manifest: manifest, commandIDs: commandIDs, inputs: inputs,
                                                    consentedHTTPSHosts: consentedHTTPSHosts)
        var content: [NSView] = [pluginSheetLabel("\(manifest.name) · \(manifest.version)", .headline)]
        for group in PluginConsentGroup.allCases {
            if let detail = details[group] {
                content.append(PluginSheetStack([pluginSheetLabel(group.localizedTitle, .subheadlineEmphasis), detail], spacing: HostStyle.Settings.subtitleGap))
            }
        }
        if showsDecisions {
            let capabilities = disclosureCapabilities(manifest: manifest, commands: disclosure.commands,
                                                      commandIDs: commandIDs, inputs: inputs)
            for capability in capabilities {
                let optional = disclosure.commands.contains {
                    manifest.optionalCapabilities(forCommand: $0).contains(capability)
                }
                let title = optional ? localized("\(capability.localizedTitle) · Optional") : capability.localizedTitle
                let row = DecisionRow(title: title)
                decisionRows[capability] = row
                content.append(row)
            }
            content.append(pluginSheetLabel(localized("Access applies Plugin-wide. Commands requiring denied access remain unavailable; optional access is skipped when not granted. Menu Items are preserved."),
                                            .caption, color: .secondaryLabelColor))
        }
        replaceItems(content)
        update(grants: grants, consentedHTTPSHosts: consentedHTTPSHosts)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(grants: [PluginCapabilityGrant], consentedHTTPSHosts: [String]) {
        let disclosure = PluginPermissionDisclosure(manifest: manifest, commandIDs: commandIDs, inputs: inputs,
                                                    consentedHTTPSHosts: consentedHTTPSHosts)
        for (group, label) in details {
            label.text = disclosure.details(for: group, appName: NativeAppScripts.installedName, scriptingDisclosure: { name in localized("\(name): anything \(name) lets scripts do, such as reading and changing its content") })
        }
        if showsDecisions {
            for (capability, row) in decisionRows {
                let decision = grants.first {
                    $0.pluginID == manifest.id && $0.pluginVersion == manifest.version && $0.capability == capability
                }?.decision ?? .notDetermined
                let granted = decision == .granted
                row.decision.text = decision == .notDetermined ? localized("Not reviewed") : decision.localizedTitle
                let title = granted ? localized("Revoke Access") : localized("Grant Access")
                row.button.title = title
                row.button.nameForAccessibility("\(title): \(manifest.name), \(capability.localizedTitle)")
                row.button.run = { [manifest, setDecision] in
                    setDecision(granted ? .denied : .granted, manifest.id, manifest.version, capability)
                }
            }
        }
        invalidateSheetLayout()
    }

    private final class DecisionRow: PluginSheetRow {
        let decision = HostLabel(color: .secondaryLabelColor)
        let button = PluginSheetButton("", action: {})

        init(title: String) {
            super.init([(HostLabel(title), .ideal), (PluginSheetRow.spacer(), .remaining), (decision, .ideal), (button, .ideal)])
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }
    }
}
