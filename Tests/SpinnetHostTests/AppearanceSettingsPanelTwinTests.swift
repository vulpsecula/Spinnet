import SpinnetTestSupport
import AppKit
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
                    try checkAppearance("appearance/\(scenario.rawValue)/scale=\(scale)", width: 392, scale: scale) {
                        let panel = AppearanceSettingsPanelView(appearance: appearance, trigger: trigger)
                        panel.heightAnchor.constraint(equalToConstant: 738).isActive = true
                        return panel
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
                    try checkAppearance("menu-size/\(value)/scale=\(scale)", width: 360, scale: scale) {
                        MenuSizeControlView(appearance: appearance)
                    }
                }
            }
        }
    }

    func testClosedChoosers() throws {
        for scale: CGFloat in [1, 1.5] {
            let width = 308 - 72 * scale - 10
            for chooser in [("Menu Font Weight", ["Regular", "Medium", "Semibold", "Bold"], 2),
                            ("Menu Font Size", ["12 pt", "13 pt (Default)", "14 pt"], 1),
                            ("Menu Font", ["System", testMenuFontFamily], 0), ("Menu Font", ["System", testMenuFontFamily], 1)] {
                try checkAppearance("chooser/\(chooser.0)/\(chooser.2)/scale=\(scale)", width: width, scale: scale) {
                    AppearanceMenuCapsuleButton(label: chooser.0, titles: chooser.1, selectedIndex: chooser.2, onSelect: { _ in })
                }
            }
        }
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
    let suite = TestDefaults.suite("SpinnetHostTests.AppearancePanel")
    let defaults = TestDefaults.open(suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    return try body(MenuAppearanceModel(defaults: defaults),
                    MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] }, trackpadConflictCheck: { _ in [] }))
}
