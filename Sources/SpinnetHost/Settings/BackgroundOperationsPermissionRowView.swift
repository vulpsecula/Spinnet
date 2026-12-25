import AppKit

final class BackgroundOperationsPermissionRowView: PermissionRowView {
    init(manage: @escaping () -> Void) {
        super.init(tile: .init(icon: .settings),
                   title: localized("Background Operations"),
                   accessibilityName: localized("Spinnet Background Operations"), action: manage)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// `need` says what it is needed for, nil when nothing needs it.
    func update(status: HostBackgroundOperationsStatus, need: String?, error: String?, working: Bool) {
        update(status: status.permissionStatusTitle(need: need),
               tone: status == .enabled ? .good : need == nil ? .neutral : .attention,
               note: need != nil && status == .approvalRequired
                   ? localized("Allow Spinnet in macOS Login Items & Extensions, then return here.") : nil,
               error: error, actionTitle: status.permissionActionTitle,
               buttonTitle: status.permissionButtonTitle, prominent: need != nil && status.asksToEnable,
               actionDisabled: working)
    }
}

extension HostBackgroundOperationsStatus {
    func permissionStatusTitle(need: String?) -> String {
        switch self {
        case .notEnabled: return need ?? localized("Not needed")
        case .approvalRequired: return need == nil ? localized("Not needed") : localized("Approval required")
        case .enabled: return localized("Granted")
        case .unavailable: return need == nil ? localized("Not needed") : localized("macOS background activity status is unavailable")
        }
    }
    /// The button says only the action; `permissionActionTitle` stays its
    /// VoiceOver title.
    var permissionButtonTitle: String {
        switch self {
        case .notEnabled, .approvalRequired: return localized("Enable")
        case .enabled: return localized("Open Settings")
        case .unavailable: return localized("Check Again")
        }
    }

    var asksToEnable: Bool { self == .notEnabled || self == .approvalRequired }

    var permissionActionTitle: String {
        switch self {
        case .notEnabled: return localized("Enable for Spinnet")
        case .approvalRequired: return localized("Approve Spinnet")
        case .enabled: return localized("Open Login Items")
        case .unavailable: return localized("Check Again")
        }
    }
}
