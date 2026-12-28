import AppKit
import SpinnetCore

final class RefusedPluginRowView: LibraryRowCardView {
    init(plugin: RefusedPlugin, source: String, updates: PluginUpdatesModel?, remove: @escaping () -> Void) {
        let warning = PluginLibraryGlyphView(.triangleAlert, size: 16, color: HostStyle.Chrome.refusedText)
        let name = HostLabel(plugin.libraryName, style: HostStyle.Settings.Font.body)
        let reason = HostLabel(plugin.localizedReason, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refusedText)
        let labels = PluginLibraryStack()
        var rows: [NSView] = [name, reason]
        if let updates, updates.offersUpdates(for: plugin.id) {
            rows.append(PluginUpdateControlsView(updates: updates, pluginID: plugin.id, pluginName: plugin.libraryName))
        }
        labels.insets.right = 12
        labels.setViews(rows, spacing: HostStyle.Settings.subtitleGap)
        let title = HostLabel(localized("Remove"), style: HostStyle.Settings.Font.bodyStrong, color: HostStyle.Chrome.refusedText)
        let capsule = PluginLibraryCapsule([title], padding: HostStyle.Settings.Space.s3, height: HostStyle.Settings.Control.sm,
                                           cornerRadius: HostStyle.Settings.Radius.sm)
        capsule.fill = { HostStyle.Settings.buttonGlass }
        capsule.border = { HostStyle.Settings.cardLine }
        capsule.shadowTint = { HostStyle.faded(HostStyle.Chrome.shadow, 0.08) }
        let button = PluginLibraryButton(title: localized("Remove Plugin: \(plugin.libraryName)"), content: capsule, feedback: .quiet(), action: remove)
        button.toolTip = localized("Remove this Plugin from the Library")
        let side = HostStyle.Settings.Control.sm
        let warningWell = PluginLibraryCapsule([warning], padding: 0, height: side, width: side,
                                               cornerRadius: HostStyle.Settings.Radius.iconWell)
        warningWell.fill = { (HostStyle.Settings.fill, nil) }
        warningWell.border = { .clear }
        let line = PluginLibraryLine([warningWell, labels, button], spacing: HostStyle.Settings.Space.s3, flexible: 1)
        line.insets = NSEdgeInsets(top: HostStyle.Settings.Space.s2_5, left: HostStyle.Settings.Space.s4,
                                  bottom: HostStyle.Settings.Space.s2_5, right: HostStyle.Settings.Space.s4)
        super.init(content: line, label: plugin.libraryAccessibilityLabel, tracksHover: false)
        toolTip = source
        for child in rows + [button] { child.setAccessibilityHelp(source) }
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}
