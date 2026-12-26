import AppKit
import SpinnetCore

/// The Library options' Recent Updates: what was updated, newest first,
/// under the day it happened. A click opens that Plugin; a failure nothing
/// has put right has Retry in its row.
enum RecentPluginUpdates {
    struct Actions {
        /// The icon that names an installed Plugin, nil for a Refused one.
        let icon: (PluginID) -> MenuItemIcon?
        let open: (PluginID) -> Void
    }

    static func item(_ updates: PluginUpdatesModel, besides siblings: [String], actions: Actions) -> NSMenuItem {
        let title = localized("Recent Updates")
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.showIcon(.history)
        guard !updates.history.isEmpty else {
            item.isEnabled = false
            item.setTrailing(localized("None yet"), of: title, besides: siblings)
            return item
        }
        if updates.history.contains(where: updates.needsRetry) {
            item.setTrailing(dot: HostStyle.Status.failed, of: title, besides: siblings, label: localized("An update failed"))
        }
        item.submenu = menu(updates, actions: actions)
        return item
    }

    static func menu(_ updates: PluginUpdatesModel, actions: Actions) -> HostRowMenu {
        let menu = HostRowMenu()
        var day: Date?
        let calendar = Calendar.current
        for record in updates.history {
            let start = calendar.startOfDay(for: record.date)
            if start != day {
                day = start
                menu.addHeader(dayTitle(start, now: updates.now(), calendar: calendar))
            }
            let plugin = updates.plugin(for: record)
            let open = plugin.map { plugin in { actions.open(plugin.id) } }
            menu.addRow(row(record, plugin: plugin, updates: updates, actions: actions), perform: open)
        }
        return menu
    }

    private static func row(_ record: PluginUpdatesModel.Record, plugin: InstalledPlugin?, updates: PluginUpdatesModel,
                            actions: Actions) -> HostMenuRow.Content {
        var content = HostMenuRow.Content(icon: plugin.flatMap { actions.icon($0.id) }, title: record.pluginName,
                                          news: record.toVersion ?? "")
        let time = record.date.formatted(.dateTime.hour().minute().locale(HostLocalization.locale))
        content.trailing = .text(time)
        if let failure = record.failure, record.isInstalled == true {
            content.dot = HostStyle.Status.needsAttention
            content.help = localized("Spinnet could not save settings: \(failure)")
        } else if let failure = record.failure {
            content.news = record.toVersion.map { localized("\($0) was not installed") } ?? localized("Update check failed")
            content.dot = HostStyle.Status.failed
            content.help = failure
            if let plugin, updates.needsRetry(record) {
                content.trailing = .button(title: localized("Retry"), label: localized("Check for Update: \(plugin.name)")) {
                    updates.checkForUpdate(plugin.id)
                }
            }
        }
        return content
    }

    static func dayTitle(_ day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return localized("Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return localized("Yesterday")
        }
        return day.formatted(.dateTime.month().day().locale(HostLocalization.locale))
    }
}
