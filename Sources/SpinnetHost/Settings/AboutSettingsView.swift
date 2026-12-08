import AppKit
import SwiftUI

struct AboutSettingsView: View {
    let metadata: ApplicationMetadata
    let activation: ActivationModel
    @ObservedObject var releases: SpinnetReleaseChecksModel
    let openURL: (URL) -> Bool
    var body: some View {
        ScrollView { HostScrolled {
            // One column (#152): which Spinnet this is, its own update
            // check, the Activation Code and the licence.
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 20) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 88, height: 88)
                        .background {
                            Circle()
                                .fill(RadialGradient(colors: [Color(red: 90 / 255, green: 150 / 255, blue: 244 / 255).opacity(0.55), .clear],
                                                     center: .center, startRadius: 0, endRadius: 43))
                                .frame(width: 124, height: 124)
                                .blur(radius: 8)
                        }
                        .accessibilityLabel(localized("\(metadata.name) application icon"))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(metadata.name).hostFont(size: 24, weight: .bold).tracking(-0.48)
                            .foregroundStyle(SwiftUIHostStyle.Chrome.strongLabel)
                            .accessibilityLabel(metadata.name)
                        Text(metadata.versionAndBuild).hostFont(size: 13).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                            .padding(.top, 2)
                            .accessibilityLabel(metadata.versionAndBuild)
                        Text(metadata.description).hostFont(size: 13).foregroundStyle(SwiftUIHostStyle.Chrome.label)
                            .padding(.top, 6)
                            .fixedSize(horizontal: false, vertical: true).accessibilityLabel(metadata.description)
                        Button { _ = openURL(metadata.sourceURL) } label: {
                            HStack(spacing: 7) {
                                Phosphor(.githubLogo, size: 15)
                                Text(localized("Source on GitHub"))
                                Phosphor(.arrowSquareOut, size: 12)
                                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                            }
                            .hostFont(size: 12.5, weight: .semibold)
                            .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                            .padding(.horizontal, 13)
                            .frame(height: 28)
                            .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.08)))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                        .accessibilityLabel(localized("Source on GitHub"))
                        .accessibilityHint(localized("Open Spinnet's source repository in the default browser."))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(22)
                .settingsCard(cornerRadius: 20)

                VStack(alignment: .leading, spacing: 6) {
                    SettingsSectionLabel(title: localized("Spinnet updates"))
                    SpinnetReleaseChecksSection(releases: releases)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 2)
                        .settingsCard()
                }

                VStack(alignment: .leading, spacing: 6) {
                    SettingsSectionLabel(title: localized("Activation"))
                    ActivationSection(activation: activation, openURL: openURL)
                }

                VStack(alignment: .leading, spacing: 6) {
                    SettingsSectionLabel(title: localized("Licence and credits"))
                    VStack(spacing: 0) {
                        aboutRow(title: localized("Licence"), value: metadata.licence)
                        SettingsRowDivider()
                        aboutRow(title: localized("Acknowledgements"), value: metadata.acknowledgements)
                        SettingsRowDivider()
                        aboutRow(title: localized("Copyright"), value: metadata.copyright)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 2)
                    .settingsCard()
                }
            }
            .frame(width: 640, alignment: .leading)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        } }
    }

    private func aboutRow(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).hostFont(size: 13, weight: .semibold).foregroundStyle(SwiftUIHostStyle.Chrome.label)
                .frame(width: 140, alignment: .leading)
            Text(value).hostFont(size: 13).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                .fixedSize(horizontal: false, vertical: true).accessibilityLabel(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 11)
    }
}

extension AboutSettingsView {
    /// About on the AppKit Settings stage.
    @MainActor static func makeSettingsPage(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool) -> NSView {
        makeSettingsPageHost(appearance: model.appearance, soft: true, page: .about) {
            AboutSettingsView(metadata: model.metadata, activation: model.activation, releases: model.spinnetReleases,
                              openURL: openURL)
        }
    }
}
