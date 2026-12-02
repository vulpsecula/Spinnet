import SwiftUI

/// Where the Settings stage is, for glass that draws the stage behind it:
/// its size, and whether it is a content page's softer stage.
struct SettingsStageInfo: Equatable {
    var size: CGSize = .zero
    var soft = false
}

private struct SettingsStageInfoKey: EnvironmentKey {
    static let defaultValue = SettingsStageInfo()
}

extension EnvironmentValues {
    var settingsStage: SettingsStageInfo {
        get { self[SettingsStageInfoKey.self] }
        set { self[SettingsStageInfoKey.self] = newValue }
    }
}

/// A Settings row's title and the note under it, as the boards set them:
/// 13-point semibold over 12-point secondary text.
struct SettingsRowText: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .hostFont(size: 13, weight: .semibold)
                .foregroundStyle(SwiftUIHostStyle.Chrome.label)
            if let detail {
                Text(detail)
                    .hostFont(size: 12)
                    .lineSpacing(1)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A row of a Settings card: text at the left, its control at the right,
/// 13 points above and below.
struct SettingsCardRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            SettingsRowText(title: title, detail: detail)
            control()
        }
        .padding(.vertical, 13)
    }
}

/// The hairline between two rows of a Settings card.
struct SettingsRowDivider: View {
    var body: some View {
        Rectangle().fill(SwiftUIHostStyle.Chrome.line(0.10)).frame(height: 0.5)
    }
}

/// The boards' pop-up button: the choice and an up-down chevron on a
/// quiet capsule, opening a menu that ticks the current choice.
struct SettingsCapsulePicker<Option: Hashable>: View {
    let label: String
    @Binding var selection: Option
    let options: [Option]
    let title: (Option) -> String
    /// What the closed button says, when it says more than the menu item.
    var selectedTitle: ((Option) -> String)?

    var body: some View {
        Menu {
            Picker(label, selection: $selection) {
                ForEach(options, id: \.self) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Text((selectedTitle ?? title)(selection))
                    .hostFont(size: 13)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    .lineLimit(1)
                Phosphor(.caretUpDown, size: 11)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .frame(height: 26)
            .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.07)))
            .contentShape(Capsule())
        }
        // A button-style menu draws its label as the view lays it out.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityValue((selectedTitle ?? title)(selection))
    }
}

/// A system permission on the Privacy board: a coloured tile, the name with
/// its state beside it, the action at the right, and what it allows below.
struct PermissionRow: View {
    struct Tile {
        let icon: PhosphorIcon
        let top: UInt32
        let bottom: UInt32
    }

    let tile: Tile
    let title: String
    let status: String
    var tone: SettingsStatusPill.Tone = .neutral
    let detail: String
    var note: String?
    var error: String?
    let actionTitle: String
    var actionDisabled = false
    let action: () -> Void
    var restart: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: tile.top), Color(hex: tile.bottom)],
                                     startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1)))
                .frame(width: 30, height: 30)
                .overlay(Phosphor(tile.icon, size: 17).foregroundStyle(.white))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title).hostFont(size: 13, weight: .semibold).foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    SettingsStatusPill(text: status, tone: tone)
                        .accessibilityLabel("\(title): \(status)")
                    Spacer(minLength: 8)
                    Button(actionTitle, action: action)
                        .buttonStyle(PanelPillButtonStyle(prominent: false))
                        .disabled(actionDisabled)
                        .accessibilityLabel(actionTitle.replacingOccurrences(of: "…", with: ""))
                }
                .frame(minHeight: 30)
                Text(detail)
                    .hostFont(size: 12)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note).hostFont(size: 11.5).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let error {
                    Text(error).hostFont(size: 11.5).foregroundStyle(.red).textSelection(.enabled)
                }
                if let restart { RestartSpinnetLink(action: restart) }
            }
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
