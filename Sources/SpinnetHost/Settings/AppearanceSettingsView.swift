import SwiftUI
import SpinnetCore

struct AppearanceSettingsView: View {
    @Binding var alternateActionMode: AlternateActionMode
    @Binding var theme: String
    @Binding var menuSize: String
    @Binding var menuItemNames: String
    @Binding var font: String
    @Binding var fontWeight: String
    @Binding var fontSize: String
    @Binding var textScale: Double
    @Binding var reducesMotion: Bool
    let beginMenuSizeAdjustment: () -> Void
    let endMenuSizeAdjustment: () -> Void
    let canUndo: Bool
    let canRedo: Bool
    let undo: () -> Void
    let redo: () -> Void
    let reset: () -> Void

    private var namesHidden: Bool { menuItemNames == MenuAppearanceConfiguration.MenuItemNames.iconOnly.rawValue }
    /// Text Size, for the room the labels and controls beside them take.
    @Environment(\.hostTextScale) private var appliedTextScale

    /// The Appearance panel: a title, then labelled sections of controls,
    /// and a foot that says changes save, with Undo, Redo and Reset.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView { HostScrolled {
                VStack(alignment: .leading, spacing: 0) {
                    Text(localized("Menu Appearance"))
                        .hostFont(size: 15, weight: .bold)
                        .tracking(-0.15)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                        .accessibilityAddTraits(.isHeader)
                    Text(localized("Shared by Editor and Runtime modes."))
                        .hostFont(size: 12)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                        .padding(.top, 2)
                        .padding(.bottom, 18)

                    section(localized("Menu Theme")) {
                        CapsuleSegments(selection: $theme, options: MenuAppearanceConfiguration.themeOptions, height: 28,
                                        title: { localized(key: $0) })
                            .accessibilityLabel(localized("Menu Theme"))
                    }
                    section(localized("Menu Size")) {
                        MenuSizeControl(menuSize: $menuSize, beginAdjustment: beginMenuSizeAdjustment,
                                        endAdjustment: endMenuSizeAdjustment, textScale: appliedTextScale)
                    }
                    // Icon Only hides the names on the Slots and on the
                    // Alternate Ring (#149); the raised Slot's hint and
                    // VoiceOver still name them.
                    section(localized("Menu Item Names")) {
                        CapsuleSegments(selection: $menuItemNames, options: MenuAppearanceConfiguration.menuItemNamesOptions,
                                        height: 28, title: { localized(key: $0) })
                            .accessibilityLabel(localized("Menu Item Names"))
                    }
                    section(localized("Menu Font")) {
                        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                            GridRow {
                                Text(localized("Typeface")).hostFont(size: 13).frame(width: 72 * appliedTextScale, alignment: .leading)
                                MenuFontPopUp(selection: $font, options: MenuAppearanceConfiguration.fontOptions, textScale: appliedTextScale)
                                    .padding(.leading, 6)
                                    .padding(.trailing, 2)
                                    .frame(maxWidth: .infinity, minHeight: 26 * appliedTextScale, maxHeight: 26 * appliedTextScale, alignment: .leading)
                                    .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.07)))
                            }
                            GridRow {
                                Text(localized("Weight")).hostFont(size: 13).frame(width: 72 * appliedTextScale, alignment: .leading)
                                Menu {
                                    Picker(localized("Menu Font Weight"), selection: $fontWeight) {
                                        ForEach(MenuAppearanceConfiguration.fontWeightOptions, id: \.self) { value in
                                            Text(localized(key: value)).tag(value)
                                        }
                                    }
                                    .pickerStyle(.inline)
                                    .labelsHidden()
                                } label: {
                                    HStack {
                                        Text(localized(key: fontWeight)).hostFont(size: 13)
                                            .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                                        Spacer(minLength: 4)
                                        Phosphor(.caretUpDown, size: 11)
                                            .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                                    }
                                    .padding(.leading, 12)
                                    .padding(.trailing, 8)
                                    .frame(maxWidth: .infinity, minHeight: 26 * appliedTextScale, maxHeight: 26 * appliedTextScale)
                                    .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.07)))
                                    .contentShape(Capsule())
                                }
                                // A button-style menu draws its label as the view lays it out.
                                .menuStyle(.button)
                                .buttonStyle(.plain)
                                .menuIndicator(.hidden)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel(localized("Menu Font Weight"))
                                .accessibilityValue(localized(key: fontWeight))
                            }
                            GridRow {
                                Text(localized("Size")).hostFont(size: 13).frame(width: 72 * appliedTextScale, alignment: .leading)
                                Menu {
                                    Picker(localized("Menu Font Size"), selection: $fontSize) {
                                        ForEach(MenuAppearanceConfiguration.fontSizeOptions, id: \.self) { points in
                                            Text(fontSizeTitle(points)).tag(String(points))
                                        }
                                    }
                                    .pickerStyle(.inline)
                                    .labelsHidden()
                                } label: {
                                    HStack {
                                        Text(fontSizeTitle(MenuAppearanceConfiguration.normalizedFontSize(fontSize)))
                                            .hostFont(size: 13)
                                            .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                                        Spacer(minLength: 4)
                                        Phosphor(.caretUpDown, size: 11)
                                            .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                                    }
                                    .padding(.leading, 12)
                                    .padding(.trailing, 8)
                                    .frame(maxWidth: .infinity, minHeight: 26 * appliedTextScale, maxHeight: 26 * appliedTextScale)
                                    .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.07)))
                                    .contentShape(Capsule())
                                }
                                .menuStyle(.button)
                                .buttonStyle(.plain)
                                .menuIndicator(.hidden)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel(localized("Menu Font Size"))
                                .accessibilityValue(fontSizeTitle(MenuAppearanceConfiguration.normalizedFontSize(fontSize)))
                            }
                        }
                        .disabled(namesHidden)
                    }
                    .opacity(namesHidden ? 0.45 : 1)
                    // How the Menu behaves after how it looks.
                    section(localized("Alternate Actions")) {
                        CapsuleSegments(selection: $alternateActionMode, options: [.rightClick, .alternateRing], height: 28,
                                        title: { $0 == .rightClick ? localized("Right Click") : localized("Alternate Ring") })
                            .accessibilityLabel(localized("Alternate Actions"))
                    }

                    // The Settings window's own: how it reads, then motion.
                    Rectangle().fill(SwiftUIHostStyle.Chrome.line(0.10)).frame(height: 0.5)
                        .padding(.bottom, 14)
                    Text(localized("Settings Window"))
                        .hostFont(size: 13, weight: .semibold)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 12)
                    section(localized("Text Size")) {
                        CapsuleSegments(selection: $textScale, options: HostTextScale.options, height: 28,
                                        title: { "\(Int(($0 * 100).rounded()))%" }) // Not localized: a percentage
                            .accessibilityLabel(localized("Text Size"))
                    }
                    section(localized("Motion")) {
                        HStack {
                            Text(localized("Reduce Motion")).hostFont(size: 13)
                            Spacer(minLength: 8)
                            Toggle(localized("Reduce Motion"), isOn: $reducesMotion)
                                .toggleStyle(.switch)
                                .labelsHidden()
                                .accessibilityLabel(localized("Reduce Motion"))
                        }
                    }
                }
                .padding(EdgeInsets(top: 20, leading: 16, bottom: 12, trailing: 16))
                .frame(maxWidth: .infinity, alignment: .leading)
            } }

            HStack(spacing: 6) {
                Phosphor(.checkCircle, size: 14).foregroundStyle(Color(hex: 0x1E9E4A))
                Text(localized("Changes save automatically"))
                    .hostFont(size: 11.5)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                footButton(.arrowUUpLeft, label: localized("Undo Appearance change"), action: undo)
                    .disabled(!canUndo)
                    .keyboardShortcut("z", modifiers: .command)
                footButton(.arrowUUpRight, label: localized("Redo Appearance change"), action: redo)
                    .disabled(!canRedo)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                Button(localized("Reset…"), action: reset)
                    .buttonStyle(PanelPillButtonStyle(prominent: false))
                    .accessibilityLabel(localized("Reset Appearance"))
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .frame(height: 52)
            .overlay(alignment: .top) { Rectangle().fill(SwiftUIHostStyle.Chrome.line(0.10)).frame(height: 0.5) }
        }
    }

    /// "13 pt", and "13 pt (Default)" for the default size.
    private func fontSizeTitle(_ points: Int) -> String {
        points == MenuAppearanceConfiguration.defaultFontSize
            ? localized("\(points) pt (Default)") : localized("\(points) pt")
    }

    private func footButton(_ icon: PhosphorIcon, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Phosphor(icon, size: 16)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(SettingsPaletteButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    private func section<Content: View>(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).panelSectionLabel().padding(.bottom, 8)
            content()
            if let note {
                Text(note)
                    .hostFont(size: 11.5)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 7)
            }
        }
        .padding(.bottom, 18)
    }
}

private struct MenuSizeControl: View {
    @Binding var menuSize: String
    let beginAdjustment: () -> Void
    let endAdjustment: () -> Void
    var textScale: CGFloat = 1
    @State private var inputValue = ""
    @State private var isEditingInput = false

    private var currentPercentage: Double {
        MenuAppearanceConfiguration.menuSizePercentage(from: menuSize)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    MenuSizeSliderRepresentable(
                        value: sizeBinding,
                        range: MenuAppearanceConfiguration.menuSizeMinimumPercentage...MenuAppearanceConfiguration.menuSizeMaximumPercentage,
                        accentColor: .controlAccentColor,
                        textScale: textScale,
                        onEditingChanged: { isEditing in
                            if isEditing {
                                beginAdjustment()
                            } else {
                                let snapped = MenuAppearanceConfiguration.snappedMenuSizePercentage(currentPercentage)
                                menuSize = MenuAppearanceConfiguration.menuSizeValue(forPercentage: snapped)
                                endAdjustment()
                            }
                        }
                    )
                    .frame(height: MenuSizeSliderView.labelHeight * textScale + MenuSizeSliderView.sliderHeight)
                    .accessibilityLabel(localized("Menu Size"))
                    .accessibilityValue(
                        localized("\(MenuAppearanceConfiguration.menuSizePercentageText(forPercentage: currentPercentage)) percent")
                    )
                }
                .frame(maxWidth: .infinity)

                HStack(spacing: 4) {
                    TextField("100", text: $inputValue, onEditingChanged: { isEditing in
                        isEditingInput = isEditing
                        if !isEditing {
                            commitInput()
                        }
                    }, onCommit: commitInput)
                    .textFieldStyle(.plain)
                    .hostFont(size: 13, monospacedDigit: true)
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 8)
                    .frame(width: 50, height: 26)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(SwiftUIHostStyle.Chrome.well(0.06)))
                    .accessibilityLabel(localized("Menu Size Percentage"))
                    Text("%")
                        .hostFont(size: 13)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                }
            }
        }
        .frame(maxWidth: 520, alignment: .leading)
        .onAppear(perform: syncInput)
        .onChange(of: menuSize) { _ in
            if !isEditingInput {
                syncInput()
            }
        }
        .onDisappear(perform: endAdjustment)
    }

    private var sizeBinding: Binding<Double> {
        Binding(
            get: { currentPercentage },
            set: { percentage in
                menuSize = MenuAppearanceConfiguration.interactiveMenuSizeValue(forPercentage: percentage)
            }
        )
    }


    private func syncInput() {
        inputValue = MenuAppearanceConfiguration.exactMenuSizeValue(forPercentage: currentPercentage)
    }

    private func commitInput() {
        guard let percentage = Double(inputValue.trimmingCharacters(in: .whitespacesAndNewlines)),
              percentage.isFinite else {
            syncInput()
            return
        }
        menuSize = MenuAppearanceConfiguration.exactMenuSizeValue(forPercentage: percentage)
        syncInput()
    }
}
