import AppKit
import SpinnetCore

enum RecentPluginUpdates {
    struct Actions {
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
        var day: Date?
        let calendar = Calendar.current
        let now = updates.now()
        let entries = updates.history.map { record in
            let start = calendar.startOfDay(for: record.date)
            let heading = start == day ? nil : dayTitle(start, now: now, calendar: calendar)
            day = start
            let plugin = updates.plugin(for: record)
            let open = plugin.map { plugin in { actions.open(plugin.id) } }
            return RecentUpdatesMenu.Entry(heading: heading, content: row(record, plugin: plugin, updates: updates, actions: actions),
                                           open: open)
        }
        return RecentUpdatesMenu(entries)
    }

    private static func row(_ record: PluginUpdatesModel.Record, plugin: InstalledPlugin?, updates: PluginUpdatesModel,
                            actions: Actions) -> HostMenuRow.Content {
        var content = HostMenuRow.Content(icon: plugin.flatMap { actions.icon($0.id) }, title: record.pluginName,
                                          news: record.toVersion ?? "", usesLibraryIcon: true)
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
