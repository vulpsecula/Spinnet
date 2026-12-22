import AppKit
import SpinnetCore

/// The Welcome Guide's System Permissions step: what each is for, and the
/// rows Privacy & Permissions shows them in.
final class WelcomeGuidePermissionsView: WelcomeGuideColumnView {
    private let privacy: PrivacyPermissionsModel
    private let rows: [(permission: PluginSystemPermission, view: PermissionRowView)]

    init(privacy: PrivacyPermissionsModel, openURL: @escaping (URL) -> Bool) {
        self.privacy = privacy
        let actions = PermissionActionColumn()
        rows = PluginSystemPermission.allCases.map { permission in
            (permission, Self.makeRow(permission, privacy: privacy, openURL: openURL, actions: actions))
        }
        super.init()
        appendText(localized("Accessibility lets Spinnet see the mouse trigger and work with selected text. Screen Recording is needed only for screenshots."))
        appendCard(rows.map(\.view))
        updatePermissions()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updatePermissions() {
        for row in rows { Self.update(row.view, for: row.permission, privacy: privacy) }
    }

    static func makeRow(_ permission: PluginSystemPermission, privacy: PrivacyPermissionsModel,
                        openURL: @escaping (URL) -> Bool, actions: PermissionActionColumn) -> PermissionRowView {
        let row = PermissionRowView(tile: PermissionTile(permission: permission), title: permission.localizedTitle) {
            privacy.performAction(for: permission, openURL: openURL)
        }
        row.actionColumn = actions
        return row
    }

    static func update(_ row: PermissionRowView, for permission: PluginSystemPermission, privacy: PrivacyPermissionsModel) {
        let granted = privacy.isGranted(permission)
        // Continue is the step's one filled button.
        let status = privacy.statusTitle(for: permission)
        row.update(status: granted ? localized("Granted") : localized("Not granted"), tone: granted ? .good : .attention,
                   note: !granted && status != localized("\(permission.localizedTitle) required") ? status : nil,
                   actionTitle: privacy.actionTitle(for: permission),
                   buttonTitle: granted ? localized("Open Settings…") : localized("Enable…"),
                   restart: privacy.offersRestart(for: permission) ? privacy.restart : nil)
    }
}
