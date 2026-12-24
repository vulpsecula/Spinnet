import AppKit
import SpinnetCore

/// An App a Plugin connects to: whether it is connected, and the button that
/// connects it.
final class PluginConnectionRowView: PrivacyLayoutView {
    private let name: String
    private let connect: HostCapsuleButton
    private let settings: HostCapsuleButton
    private let progress = NSProgressIndicator()
    private let row: SettingsControlRow

    init(name: String, leading: CGFloat = HostStyle.Settings.Space.s4, connect action: @escaping () -> Void) {
        self.name = name
        connect = HostCapsuleButton(title: localized("Connect"), height: HostStyle.Settings.Control.sm, action: action)
        connect.accessibleName = localized("Connect \(name)")
        settings = HostCapsuleButton(title: localized("Open Settings"), height: HostStyle.Settings.Control.sm) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        }
        settings.accessibleName = localized("Open Automation Settings")
        progress.style = .spinning
        progress.controlSize = .small
        row = SettingsControlRow(title: name, leading: leading, controls: [progress, settings, connect])
        super.init()
        addSubview(row)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ status: ExternalAppConnectionStatus) {
        progress.isHidden = status != .busy
        if status == .busy { progress.startAnimation(nil) } else { progress.stopAnimation(nil) }
        connect.isHidden = status == .busy || status.isConnected
        connect.isEnabled = status != .notInstalled && status != .capabilityDenied && status != .ownerInvalid
        settings.isHidden = status != .permissionDenied
        row.update(detail: status.settingsMessage(for: name),
                   dot: status == .busy || status.isConnected ? nil : HostStyle.Status.needsAttention)
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let height = row.contentHeight(forWidth: width)
        place(row, y: 0, width: width, height: height, placing: placing)
        return height
    }
}
