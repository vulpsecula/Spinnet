import SwiftUI

/// General's Spinnet release checks: the daily automatic check, Check Now,
/// a newer release with a link to its page, and why the last check did not
/// complete. A failure is reported here only, never as an alert.
struct SpinnetReleaseChecksSection: View {
    @ObservedObject var releases: SpinnetReleaseChecksModel

    private let title = localized("Check for Spinnet updates automatically")
    private var detail: String {
        releases.isDevelopmentBuild
            ? SpinnetReleaseChecksModel.developmentBuildNote
            : localized("Once a day, ask GitHub for a newer Spinnet release. Nothing downloads or installs.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsCardRow(title: title, detail: detail) {
                Toggle(title, isOn: $releases.checksAutomatically)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .disabled(releases.isDevelopmentBuild)
                    .accessibilityLabel(title)
                    .accessibilityHint(detail)
            }
            SettingsRowDivider()
            // The last check, as the About board shows it: a status glyph,
            // what was found and when, then Check Now.
            HStack(alignment: .center, spacing: 10) {
                statusGlyph.frame(width: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(releases.summary)
                        .hostFont(size: 12.5, weight: .semibold)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                        .fixedSize(horizontal: false, vertical: true)
                    if let failure = releases.shownFailure, !releases.isChecking {
                        Text(failure)
                            .hostFont(size: 11.5)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(failure)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if releases.availableRelease != nil {
                    Button(localized("View Release"), action: releases.openAvailableRelease)
                        .buttonStyle(PanelPillButtonStyle(prominent: true))
                        .accessibilityHint(localized("Open the release page on GitHub. Nothing is downloaded."))
                }
                Button(localized("Check Now"), action: releases.checkNow)
                    .buttonStyle(PanelPillButtonStyle(prominent: false))
                    .disabled(releases.isChecking)
                    .accessibilityLabel(localized("Check Now for Spinnet updates"))
            }
            .padding(.vertical, 13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var statusGlyph: some View {
        if releases.isChecking {
            ProgressView().controlSize(.small)
        } else if releases.availableRelease != nil {
            Phosphor(.arrowCircleUp, size: 16).foregroundStyle(Color.accentColor)
        } else if releases.shownFailure != nil {
            Phosphor(.warning, size: 16).foregroundStyle(.orange)
        } else if case .upToDate = releases.status {
            Phosphor(.checkCircle, size: 16).foregroundStyle(Color(hex: 0x1E9E4A))
        } else {
            Phosphor(.clock, size: 16).foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
        }
    }
}
