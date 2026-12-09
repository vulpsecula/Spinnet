import SwiftUI

struct HostBackgroundOperationsPermissionView: View {
    let status: HostBackgroundOperationsStatus
    let error: String?
    var working = false
    let manage: () -> Void

    var body: some View {
        PermissionRow(
            tile: .init(icon: .gearFine, top: 0xA3ABBC, bottom: 0x5D6577),
            title: localized("Background Operations"), status: status.permissionStatusTitle,
            tone: status == .enabled ? .good : status == .approvalRequired ? .attention : .neutral,
            detail: localized("Allows Spinnet to perform system changes for Tasks you confirm. macOS may also ask for administrator approval for a specific operation."),
            note: status == .approvalRequired ? localized("Allow Spinnet in macOS Login Items & Extensions, then return here.") : nil,
            error: error, actionTitle: status.permissionActionTitle, actionDisabled: working, action: manage)
            .accessibilityLabel(localized("Spinnet Background Operations"))
    }
}
