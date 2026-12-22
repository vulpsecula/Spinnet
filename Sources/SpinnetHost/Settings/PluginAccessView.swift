import AppKit
import SpinnetCore

func disclosureCapabilities(manifest: PluginManifest, commands: [CommandDeclaration], commandIDs: Set<CommandID>?,
                            inputs: [CommandID: JSONValue]) -> [PluginCapability] {
    manifest.capabilities.filter { capability in
        commandIDs == nil || commands.contains {
            manifest.requiredCapabilities(for: $0, input: inputs[$0.id]).contains(capability)
                || manifest.optionalCapabilities(forCommand: $0).contains(capability)
        }
    }
}

class PluginAccessDetailRow: PrivacyLayoutView {
    private let dot = HostView()
    private let name: HostLabel
    private let status = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let action: NSView?
    private var dotColor = HostStyle.Chrome.tertiary

    init(title: String, action: NSView? = nil) {
        name = HostLabel(title, style: HostStyle.Settings.Font.bodyStrong)
        self.action = action
        super.init()
        dot.setAccessibilityElement(false)
        dot.layer?.cornerRadius = 2.5
        for view in [dot, name, status] { addSubview(view) }
        if let action { addSubview(action) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateStatus(_ text: String, color: NSColor) {
        status.text = text
        dotColor = color
        refreshLayerColors()
        invalidatePrivacyLayout()
    }

    override func updateLayerColors() { dot.layer?.backgroundColor = dotColor.cgColor }

    /// The Privacy board, option C: the name 32 in, its status 2 under it.
    static let textX = HostStyle.Settings.Space.s8
    static let statusGap = HostStyle.Settings.subtitleGap

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let actionSize = action?.intrinsicContentSize ?? .zero
        let inset = HostStyle.Settings.Space.s4
        let textX = Self.textX
        let textWidth = max(1, width - textX - inset - actionSize.width - (action == nil ? 0 : HostStyle.Settings.Space.s3))
        let nameHeight = name.size(forWidth: textWidth).height
        let statusHeight = status.size(forWidth: textWidth).height
        let pad = HostStyle.Settings.Space.s2
        let height = max(HostStyle.Settings.Control.lg, nameHeight + Self.statusGap + statusHeight + 2 * pad)
        let y = (height - nameHeight - Self.statusGap - statusHeight) / 2
        // The dot keeps the row's 12 gap to the name.
        place(dot, x: textX - HostStyle.Settings.Space.s3 - 5, y: (height - 5) / 2, width: 5, height: 5, placing: placing)
        place(name, x: textX, y: y, width: textWidth, height: nameHeight, placing: placing)
        place(status, x: textX, y: y + nameHeight + Self.statusGap, width: textWidth, height: statusHeight, placing: placing)
        if let action {
            place(action, x: width - inset - actionSize.width, y: (height - actionSize.height) / 2,
                  width: actionSize.width, height: actionSize.height, placing: placing)
        }
        return height
    }
}

final class PluginCapabilityRow: PluginAccessDetailRow {
    private let capability: PluginCapability
    private let manifest: PluginManifest
    private let privacy: PrivacyPermissionsModel
    private let actionButton = PanelPillButton(title: "", prominent: false, action: {})
    private let optional: Bool
    private var granted = false

    init(capability: PluginCapability, manifest: PluginManifest, privacy: PrivacyPermissionsModel) {
        self.capability = capability
        self.manifest = manifest
        self.privacy = privacy
        optional = manifest.commands.contains { manifest.optionalCapabilities(forCommand: $0).contains(capability) }
        super.init(title: capability.localizedTitle, action: actionButton)
        actionButton.actionHandler = { [weak self] in
            guard let self else { return }
            self.privacy.setCapabilityDecision(self.granted ? .denied : .granted, for: manifest.id,
                                               pluginVersion: manifest.version, capability: capability)
        }
        updateDecision()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateDecision() {
        let decision = privacy.capabilityGrants(for: manifest).first { $0.capability == capability }?.decision ?? .notDetermined
        granted = decision == .granted
        let title = decision == .notDetermined ? localized("Not reviewed") : decision.localizedTitle
        let dotColor: NSColor = granted ? .systemGreen : decision == .denied ? .systemRed : HostStyle.Chrome.tertiary
        updateStatus(optional ? localized("Optional · \(title)") : title, color: dotColor)
        actionButton.title = granted ? localized("Revoke") : localized("Grant")
        let label = "\(granted ? localized("Revoke Access") : localized("Grant Access")): \(manifest.name), \(capability.localizedTitle)"
        actionButton.setAccessibilityLabel(label)
        actionButton.setAccessibilityTitle("")
        actionButton.cell?.setAccessibilityLabel(label)
        actionButton.cell?.setAccessibilityTitle("")
    }
}
