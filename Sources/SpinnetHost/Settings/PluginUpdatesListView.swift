import AppKit
import SpinnetCore

final class PluginUpdatesListView: PluginLibraryLayout {
    private let stack = PluginLibraryStack()

    init(updates: PluginUpdatesModel, presets: [MenuItemPreset], row: (MenuItemPreset) -> NSView) {
        let message = updates.isCheckingAll ? localized("Checking for updates…")
            : presets.isEmpty ? localized("All Plugins are up to date") : Self.availableTitle(presets.count)
        let summary = PluginLibraryStack()
        var labels = [HostLabel.library(message, weight: .semibold)]
        if let failure = updates.runFailure {
            labels.append(.library(failure, size: 11.5, color: .systemOrange))
        } else if let checked = Self.lastChecked(updates) {
            labels.append(.library(checked, size: 11.5, color: HostStyle.Chrome.secondary))
        }
        summary.setViews(labels, spacing: 1)
        var headerParts: [NSView] = [summary, NSView()]
        if presets.count > 1 {
            headerParts.append(PanelPillButton(title: localized("Update All"), prominent: true, action: updates.updateAll))
        }
        let header = PluginLibraryLine(headerParts, spacing: 8, flexible: 0)
        header.insets = NSEdgeInsets(top: 0, left: 4, bottom: 2, right: 4)
        super.init()
        stack.alignment = .fill
        stack.setViews([header, PluginLibraryCardGrid(presets.map(row))], spacing: 8)
        addSubview(stack)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { stack.measure(width: width) }
    override func placeContent() { stack.frame = bounds }

    static func availableTitle(_ count: Int) -> String {
        count == 1 ? localized("1 Plugin update available") : localized("\(count) Plugin updates available")
    }

    static func lastChecked(_ updates: PluginUpdatesModel) -> String? {
        guard let last = updates.shownLastCheck else { return nil }
        return localized("Last checked \(last.formatted(.relative(presentation: .named).locale(HostLocalization.locale)))")
    }
}
