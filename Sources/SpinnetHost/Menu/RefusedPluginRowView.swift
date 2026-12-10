import AppKit
import SpinnetCore

final class RefusedPluginRowView: LibraryRowCardView {
    init(plugin: RefusedPlugin, source: String, updates: PluginUpdatesModel?, remove: @escaping () -> Void) {
        let warning = PluginLibraryGlyphView(.warning, size: 24, color: HostStyle.Chrome.refused)
        let name = HostLabel.library(plugin.libraryName, size: 13.5, weight: .semibold)
        let reason = HostLabel.library(plugin.reason, size: 12, color: HostStyle.Chrome.refusedText)
        let labels = PluginLibraryStack()
        var rows: [NSView] = [name, reason]
        if let updates, updates.offersUpdates(for: plugin.id) {
            rows.append(PluginUpdateControlsView(updates: updates, pluginID: plugin.id, pluginName: plugin.libraryName))
        }
        labels.insets.right = 12
        labels.setViews(rows, spacing: 1)
        let button = PluginLibraryToolButton(icon: .trash, label: localized("Remove Plugin: \(plugin.libraryName)"), size: 30, action: remove)
        button.toolTip = localized("Remove this Plugin from the Library")
        let warningFrame = PluginLibraryFixedFrame(warning, width: 30, height: 30)
        // The warning's optical centre sits half a point below the
        // centre of its 30-point frame.
        warningFrame.contentOffsetY = 0.5
        let line = PluginLibraryLine([warningFrame, labels, button],
                                     spacing: 12, flexible: 1, topAligned: true)
        line.insets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 10)
        super.init(content: line, label: plugin.libraryAccessibilityLabel, tracksHover: false)
        toolTip = source
        for child in rows + [button] { child.setAccessibilityHelp(source) }
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}
