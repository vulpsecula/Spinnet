import SwiftUI

/// General's language choice: System, English or 简体中文, applied when
/// Spinnet relaunches.
struct InterfaceLanguageRow: View {
    @ObservedObject var language: InterfaceLanguageModel

    static func accessibleNames(for language: InterfaceLanguageModel) -> [String] {
        var names = [localized("Language")]
        if language.offersRelaunch {
            names.append(localized("Relaunch"))
        } else if language.needsRelaunch {
            names.append(quitNote)
        }
        return names
    }

    private static var quitNote: String {
        localized("Quit and open Spinnet again to use the new language.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsCardRow(title: localized("Language"),
                            detail: localized("Spinnet's own text. Plugins show their text as they provide it.")) {
                SettingsCapsulePicker(label: localized("Language"), selection: $language.choice,
                                      options: InterfaceLanguage.allCases, title: \.title,
                                      selectedTitle: { choice in
                                          // System names the language it resolves to.
                                          guard choice == .system else { return choice.title }
                                          let resolved = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
                                              ? InterfaceLanguage.simplifiedChinese : .english
                                          return localized("System (\(resolved.title))")
                                      })
            }
            if language.offersRelaunch {
                HStack(spacing: 12) {
                    Text(localized("Relaunch Spinnet to use the new language."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button(localized("Relaunch"), action: language.relaunch)
                        .controlSize(.small)
                        .accessibilityLabel(localized("Relaunch"))
                }
            } else if language.needsRelaunch {
                Text(Self.quitNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, language.offersRelaunch || language.needsRelaunch ? 12 : 0)
    }
}
