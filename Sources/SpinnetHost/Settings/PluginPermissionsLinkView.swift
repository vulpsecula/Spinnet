import AppKit

final class PluginPermissionsLinkView: PluginSheetStack {
    init(pluginName: String, open: @escaping () -> Void) {
        let button = PluginSheetButton(localized("Manage Permissions"), action: open)
        button.nameForAccessibility(localized("Manage Permissions for \(pluginName)"))
        super.init([
            pluginSheetLabel(localized("Permissions"), .headline),
            pluginSheetLabel(localized("Manage access separately. Permission changes take effect immediately; Save and Cancel apply only to Plugin Settings."),
                             .caption, color: .secondaryLabelColor),
            button
        ], spacing: 8, padding: Self.disclosurePadding, fill: Self.disclosureFill, radius: 12, fillsWidth: true)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}
