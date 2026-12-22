import AppKit

final class BackgroundOperationsPermissionRowView: PermissionRowView {
    init(manage: @escaping () -> Void) {
        super.init(tile: .init(icon: .gearFine),
                   title: localized("Background Operations"),
                   accessibilityName: localized("Spinnet Background Operations"), action: manage)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(status: HostBackgroundOperationsStatus, error: String?, working: Bool) {
        update(status: status.permissionStatusTitle,
               tone: status == .enabled ? .good : status == .approvalRequired ? .attention : .neutral,
               note: status == .approvalRequired ? localized("Allow Spinnet in macOS Login Items & Extensions, then return here.") : nil,
               error: error, actionTitle: status.permissionActionTitle,
               buttonTitle: status.permissionButtonTitle, prominent: status.asksToEnable,
               actionDisabled: working)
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
    /// The button says only the action; `permissionActionTitle` stays its
    /// VoiceOver title.
    var permissionButtonTitle: String {
        switch self {
        case .notEnabled, .approvalRequired: return localized("Enable…")
        case .enabled: return localized("Open Settings…")
        case .unavailable: return localized("Check Again")
        }
    }

    var asksToEnable: Bool { self == .notEnabled || self == .approvalRequired }

    var permissionActionTitle: String {
        switch self {
        case .notEnabled: return localized("Enable for Spinnet…")
        case .approvalRequired: return localized("Approve Spinnet…")
        case .enabled: return localized("Open Login Items…")
        case .unavailable: return localized("Check Again")
        }
    }
}
