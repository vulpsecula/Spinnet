import AppKit

final class BackgroundOperationsPermissionRowView: PermissionRowView {
    init(manage: @escaping () -> Void) {
        super.init(tile: .init(icon: .gearFine, top: 0xA3ABBC, bottom: 0x5D6577),
                   title: localized("Background Operations"),
                   detail: localized("Allows Spinnet to perform system changes for Tasks you confirm. macOS may also ask for administrator approval for a specific operation."),
                   accessibilityName: localized("Spinnet Background Operations"), action: manage)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(status: HostBackgroundOperationsStatus, error: String?, working: Bool) {
        update(status: status.permissionStatusTitle,
               tone: status == .enabled ? .good : status == .approvalRequired ? .attention : .neutral,
               note: status == .approvalRequired ? localized("Allow Spinnet in macOS Login Items & Extensions, then return here.") : nil,
               error: error, actionTitle: status.permissionActionTitle, actionDisabled: working)
    }
}

extension HostBackgroundOperationsStatus {
    var permissionStatusTitle: String {
        switch self {
        case .notEnabled: return localized("Not enabled")
        case .approvalRequired: return localized("Approval required")
        case .enabled: return localized("Enabled for Spinnet")
        case .unavailable: return localized("macOS background activity status is unavailable")
        }
    }
    var permissionActionTitle: String {
        switch self {
        case .notEnabled: return localized("Enable for Spinnet…")
        case .approvalRequired: return localized("Approve Spinnet…")
        case .enabled: return localized("Open Login Items…")
        case .unavailable: return localized("Check Again")
        }
    }
}
