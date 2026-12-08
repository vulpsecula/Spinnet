import AppKit
import SwiftUI
import SpinnetCore

/// A Library entry's Check for Update and Update controls, shown only for a
/// Plugin that declares an Update Source.
struct PluginUpdateControls: View {
    @ObservedObject var updates: PluginUpdatesModel
    let pluginID: PluginID
    let pluginName: String

    var body: some View {
        if updates.offersUpdates(for: pluginID) {
            HStack(spacing: 8) {
                switch updates.status(for: pluginID) {
                case .checking:
                    ProgressView().controlSize(.small)
                    Text(localized("Checking for update…"))
                case .available:
                    Button(localized("Update to \(updates.availableVersion(for: pluginID) ?? "")")) {
                        updates.reviewUpdate(for: pluginID)
                    }
                        .controlSize(.small)
                        .accessibilityLabel(localized("Update \(pluginName) to \(updates.availableVersion(for: pluginID) ?? "")"))
                default:
                    Button(localized("Check for Update")) { updates.checkForUpdate(pluginID) }
                        .controlSize(.small)
                        .accessibilityLabel(localized("Check for Update: \(pluginName)"))
                }
                if updates.status(for: pluginID) != .checking, let message = updates.message(for: pluginID) {
                    Text(message)
                        .foregroundStyle(updates.status(for: pluginID) == .failed || updates.status(for: pluginID) == .refused
                                         ? Color.orange : Color.secondary)
                        .lineLimit(2)
                        .help(message)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

/// The top of the Plugins panel's Installed tab (#146): a banner while
/// updates are found or checked for, or when the last check failed, then
/// Check All for Updates and the Auto-update switch.
struct PluginUpdatesBanner: View {
    @ObservedObject var updates: PluginUpdatesModel

    private let autoUpdateDetail = localized("When on, Spinnet checks daily and applies accepted Plugin updates. Manual updates ask you to confirm.")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            banner
            HStack(spacing: 8) {
                Button {
                    updates.checkNow()
                } label: {
                    HStack(spacing: 6) {
                        Phosphor(.arrowsClockwise, size: 13)
                            .foregroundStyle(SwiftUIHostStyle.Chrome.body)
                        Text(localized("Check All for Updates"))
                    }
                }
                .buttonStyle(PanelPillButtonStyle(prominent: false))
                .disabled(updates.isCheckingAll || !updates.canCheckAll)
                .help(updates.canCheckAll ? "" : localized("No installed Plugin declares an Update Source."))
                Spacer(minLength: 0)
                Text(localized("Auto-update"))
                    .hostFont(size: 12)
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                Toggle(localized("Update Plugins automatically"), isOn: $updates.checksAutomatically)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .accessibilityLabel(localized("Update Plugins automatically"))
                    .accessibilityHint(autoUpdateDetail)
                    .help(autoUpdateDetail)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder private var banner: some View {
        if updates.isCheckingAll {
            bannerBox(tint: .accentColor) {
                ProgressView().controlSize(.small).frame(width: 22, height: 22)
            } text: {
                Text(localized("Checking for updates…")).hostFont(size: 13, weight: .semibold)
            }
        } else if updates.availableUpdateCount > 0 {
            bannerBox(tint: .accentColor) {
                Phosphor(.arrowCircleUp, size: 22).foregroundStyle(Color.accentColor)
            } text: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(updates.availableUpdateCount == 1 ? localized("1 Plugin update available")
                         : localized("\(updates.availableUpdateCount) Plugin updates available"))
                        .hostFont(size: 13, weight: .semibold)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    if let checked = lastChecked {
                        Text(checked).hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    }
                }
            } trailing: {
                Button(localized("Update All"), action: updates.updateAll)
                    .buttonStyle(PanelPillButtonStyle(prominent: true))
            }
        } else if let failure = updates.runFailure {
            bannerBox(tint: .orange) {
                Phosphor(.warning, size: 20).foregroundStyle(.orange)
            } text: {
                Text(failure).hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityLabel(failure)
        }
    }

    private var lastChecked: String? {
        guard let last = updates.shownLastCheck else { return nil }
        let relative = last.formatted(.relative(presentation: .named).locale(HostLocalization.locale))
        return localized("Last checked \(relative)")
    }

    private func bannerBox<Icon: View, Label: View, Trailing: View>(
        tint: Color, @ViewBuilder icon: () -> Icon, @ViewBuilder text: () -> Label,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) -> some View {
        HStack(spacing: 10) {
            icon()
            text().frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 10))
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint.opacity(0.08)))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
    }
}

/// The Plugins panel's add menu also holds the less frequent update
/// settings: the summary after updating and the recent updates.
struct PluginUpdateMenuItems: View {
    @ObservedObject var updates: PluginUpdatesModel

    var body: some View {
        Toggle(localized("Show a summary after updating Plugins"), isOn: $updates.showsUpdateSummary)
        if !updates.history.isEmpty {
            Menu(localized("Recent Plugin Updates")) {
                ForEach(updates.history) { record in
                    Text(PluginUpdateHistoryRow.title(of: record))
                }
            }
        }
    }
}

struct PluginUpdateReviewSheet: View {
    let confirmation: PluginUpdatesModel.Confirmation
    let onDecline: () -> Void
    let onUpdate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(localized("Review Plugin Updates"))
                .font(.title2.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(confirmation.items) { item in
                        PluginUpdateReviewRow(item: item)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button(localized("Not Now"), role: .cancel, action: onDecline)
                    .keyboardShortcut(.defaultAction)
                Spacer()
                let count = confirmation.items.count
                Button(count == 1 ? localized("Update") : localized("Update \(count) Plugins"), action: onUpdate)
            }
        }
        .padding(24)
        .frame(width: 600, height: 420)
        .onExitCommand(perform: onDecline)
    }
}

private struct PluginUpdateReviewRow: View {
    let item: PluginUpdatesModel.Confirmation.Item

    var body: some View {
        let review = item.offer.review
        let manifest = item.offer.manifest
        VStack(alignment: .leading, spacing: 6) {
            Text(localized("\(item.installed.name) · \(item.installedVersion) → \(manifest.version)"))
                .font(.headline)
            if !review.requestedAccess.isEmpty {
                Text(localized("Review this access in Plugin Settings after updating."))
                    .font(.subheadline)
                ForEach(review.requestedAccess, id: \.self) { capability in
                    Label(capability.localizedTitle, systemImage: "checkmark.shield")
                }
            }
            ForEach(review.unmetPrerequisites, id: \.kind) { prerequisite in
                Label(prerequisite.localizedInstallationNote, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A recent Plugin update as one line of the add menu's Recent Plugin
/// Updates: what changed, when, and what went wrong or still needs review.
private enum PluginUpdateHistoryRow {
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

extension PluginUpdateReviewSheet {
    @MainActor static func makeSettingsSheet(confirmation: PluginUpdatesModel.Confirmation, onDecline: @escaping () -> Void,
                                             onUpdate: @escaping () -> Void) -> NSViewController {
        NSHostingController(rootView: PluginUpdateReviewSheet(confirmation: confirmation, onDecline: onDecline,
                                                              onUpdate: onUpdate))
    }
}
