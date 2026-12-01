import SwiftUI

struct HostBackgroundOperationsPermissionView: View {
    let status: HostBackgroundOperationsStatus
    let error: String?
    var working = false
    let manage: () -> Void

    private var statusLabel: String {
        switch status {
        case .notEnabled: return localized("Not enabled")
        case .approvalRequired: return localized("Approval required")
        case .enabled: return localized("Enabled for Spinnet")
        case .unavailable: return localized("macOS background activity status is unavailable")
        }
    }
    private var actionTitle: String {
        switch status {
        case .notEnabled: return localized("Enable for Spinnet…")
        case .approvalRequired: return localized("Approve Spinnet…")
        case .enabled: return localized("Open Login Items…")
        case .unavailable: return localized("Check Again")
        }
    }
    var body: some View {
        PermissionRow(
            tile: .init(icon: .gearFine, top: 0xA3ABBC, bottom: 0x5D6577),
            title: localized("Background Operations"), status: statusLabel,
            tone: status == .enabled ? .good : status == .approvalRequired ? .attention : .neutral,
            detail: localized("Allows Spinnet to perform system changes for Tasks you confirm. macOS may also ask for administrator approval for a specific operation."),
            note: status == .approvalRequired ? localized("Allow Spinnet in macOS Login Items & Extensions, then return here.") : nil,
            error: error, actionTitle: actionTitle, actionDisabled: working, action: manage)
            .accessibilityLabel(localized("Spinnet Background Operations"))
    }
}
