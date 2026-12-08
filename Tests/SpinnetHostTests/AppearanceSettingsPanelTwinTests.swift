import AppKit
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class AppearanceSettingsPanelTwinTests: XCTestCase {
    func testPanel() throws {
        for scale: CGFloat in [1, 1.5] {
            for scenario in PanelScenario.allCases {
                try withAppearanceModels { appearance, trigger in
                    appearance.textScale = scale
                    scenario.configure(appearance)
                    try twin("appearance/\(scenario.rawValue)/scale=\(scale)", width: 340, scale: scale) {
                        let panel = AppearanceSettingsPanelView(appearance: appearance, trigger: trigger)
                        panel.heightAnchor.constraint(equalToConstant: 720).isActive = true
                        return panel
                    } swiftUI: {
                        original(appearance, trigger: trigger).frame(height: 720)
                    }
                }
            }
        }
    }

    func testMenuSize() throws {
        for scale: CGFloat in [1, 1.5] {
            for value in ["Medium", "117"] {
                try withAppearanceModels { appearance, _ in
                    appearance.menuSize = value
                    try twin("menu-size/\(value)/scale=\(scale)", width: 308, scale: scale) {
                        MenuSizeControlView(appearance: appearance)
                    } swiftUI: {
                        MenuSizeControl(menuSize: .constant(value), beginAdjustment: {}, endAdjustment: {}, textScale: scale)
                    }
                }
            }
        }
    }

    func testClosedChoosers() throws {
        for scale: CGFloat in [1, 1.5] {
            let width = 308 - 72 * scale - 10
            for chooser in [("Menu Font Weight", ["Regular", "Medium", "Semibold", "Bold"], 2),
                            ("Menu Font Size", ["12 pt", "13 pt (Default)", "14 pt"], 1)] {
                try twin("chooser/\(chooser.0)/scale=\(scale)", width: width, scale: scale) {
                    AppearanceMenuCapsuleButton(label: chooser.0, titles: chooser.1, selectedIndex: chooser.2, onSelect: { _ in })
                } swiftUI: {
                    originalChooser(name: chooser.0, titles: chooser.1, selected: chooser.2, scale: scale)
                }
            }
            for value in ["System", testMenuFontFamily] {
                try twin("typeface/\(value)/scale=\(scale)", width: width - 8, scale: scale) {
                    let button = MenuFontPopUpButton(selection: value, options: MenuAppearanceConfiguration.fontOptions)
                    button.textScale = scale
                    button.heightAnchor.constraint(equalToConstant: 26 * scale).isActive = true
                    return button
                } swiftUI: {
                    MenuFontPopUp(selection: .constant(value), options: MenuAppearanceConfiguration.fontOptions, textScale: scale)
                        .frame(height: 26 * scale)
                }
            }
        }
    }

    private func original(_ appearance: MenuAppearanceModel, trigger: MenuTriggerModel) -> AppearanceSettingsView {
        AppearanceSettingsView(
            alternateActionMode: .constant(trigger.alternateActionMode),
            theme: .constant(appearance.theme),
            menuSize: .constant(appearance.menuSize),
            menuItemNames: .constant(appearance.menuItemNames),
            font: .constant(appearance.font),
            fontWeight: .constant(appearance.fontWeight),
            fontSize: .constant(appearance.fontSize),
            textScale: .constant(appearance.textScale),
            reducesMotion: .constant(appearance.reducesMotion),
            beginMenuSizeAdjustment: appearance.beginMenuSizeAdjustment,
            endMenuSizeAdjustment: appearance.endMenuSizeAdjustment,
            canUndo: appearance.canUndo,
            canRedo: appearance.canRedo,
            undo: appearance.undo,
            redo: appearance.redo,
            reset: appearance.reset
        )
    }

    private func originalChooser(name: String, titles: [String], selected: Int, scale: CGFloat) -> some View {
        Menu {
            Picker(name, selection: .constant(selected)) {
                ForEach(titles.indices, id: \.self) { index in Text(titles[index]).tag(index) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack {
                Text(titles[selected]).hostFont(size: 13)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                Spacer(minLength: 4)
                Phosphor(.caretUpDown, size: 11)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, minHeight: 26 * scale, maxHeight: 26 * scale)
            .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.07)))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel(name)
        .accessibilityValue(titles[selected])
    }

    private enum PanelScenario: String, CaseIterable {
        case defaults, iconOnly, customFont, undo

        func configure(_ model: MenuAppearanceModel) {
            switch self {
            case .defaults: break
            case .iconOnly: model.menuItemNames = "Icon Only"
            case .customFont:
                model.font = MenuAppearanceConfiguration.fontOptions.dropFirst().first ?? "System"
                model.fontWeight = "Bold"
                model.fontSize = "18"
            case .undo: model.theme = "Light"
            }
        }
    }
}

@MainActor
func withAppearanceModels<T>(_ body: (MenuAppearanceModel, MenuTriggerModel) throws -> T) throws -> T {
    let suite = "SpinnetHostTests.AppearancePanel.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    return try body(MenuAppearanceModel(defaults: defaults),
                    MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] }, trackpadConflictCheck: { _ in [] }))
}
