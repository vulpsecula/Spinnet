import AppKit
import SpinnetCore

enum PluginUpdateHistoryRow {
    static func title(of record: PluginUpdatesModel.Record) -> String {
        let what: String
        if let to = record.toVersion {
            let from = record.fromVersion ?? localized("Unknown version")
            what = localized("\(record.pluginName) · \(from) → \(to)")
        } else {
            what = localized("\(record.pluginName) · Update check failed")
        }
        let when = record.date.formatted(.dateTime.month().day().hour().minute().locale(HostLocalization.locale))
        var parts = [what, when]
        if let failure = record.failure { parts.append(failure) }
        if record.leftNewAccessUndecided { parts.append(localized("Review new access in Plugin Settings")) }
        return parts.joined(separator: " · ")
    }
}
