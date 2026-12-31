import AppKit
import SpinnetCore

struct MenuAppearanceConfiguration: Equatable {
    enum Theme: String, CaseIterable, Hashable {
        case system = "System"
        case light = "Light"
        case dark = "Dark"
    }

    enum MenuItemNames: String, CaseIterable, Hashable {
        case iconAndName = "Icon and Name"
        case iconOnly = "Icon Only"
    }

    enum Size: String, CaseIterable, Hashable {
        case small = "Small"
        case medium = "Medium"
        case large = "Large"

        var percentage: Double {
            switch self {
            case .small: return 50
            case .medium: return 100
            case .large: return 150
            }
        }
    }

    struct MenuFont: RawRepresentable, Equatable, Hashable {
        let rawValue: String

        init(rawValue: String) {
            self.rawValue = rawValue
        }

        static let system = MenuFont(rawValue: "System") // Not localized: a saved value, shown through localized(key:)

        func makeFont(
            ofSize size: CGFloat,
            weight: MenuFontWeight = .semibold
        ) -> NSFont {
            let systemFont = NSFont.systemFont(ofSize: size, weight: weight.nsWeight)

            if rawValue == Self.system.rawValue {
                return systemFont
            }

            return NSFontManager.shared.font(
                withFamily: rawValue,
                traits: [],
                weight: weight.fontManagerWeight,
                size: size
            ) ?? systemFont
        }
    }

    enum MenuFontWeight: String, CaseIterable, Hashable {
        case regular = "Regular"
        case medium = "Medium"
        case semibold = "Semibold"
        case bold = "Bold"

        var nsWeight: NSFont.Weight {
            switch self {
            case .regular: return .regular
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            }
        }

        var fontManagerWeight: Int {
            switch self {
            case .regular: return 4
            case .medium: return 6
            case .semibold: return 8
            case .bold: return 9
            }
        }
    }

    static let defaultConfiguration = MenuAppearanceConfiguration()
    static let themeOptions = Theme.allCases.map(\.rawValue)
    static let menuSizeOptions = Size.allCases.map(\.rawValue)
    static let menuSizeMinimumPercentage = 50.0
    static let menuSizeMaximumPercentage = 150.0
    static let hubSizeRange = 60.0...140.0
    static let hubSizeSnapDistance = 4.0
    static let mediumHubRadius: CGFloat = 63
    static let hubOverlap: CGFloat = 6
    static let mediumGeometryScale: CGFloat = 1.5
    static let mediumOuterRadius = 142 * mediumGeometryScale
    static let largestOuterRadius = mediumOuterRadius * menuSizeMaximumPercentage / 100
    /// Set once saved sizes use the 50–150% scale; before #136 the same
    /// value meant 1.5 times as much.
    static let menuSizeScaleDefaultsKey = "appearance.menu-size-scale"
    static let menuSizeSnapDistance = 5.0
    static let menuSizeSnapPoints = Size.allCases.map(\.percentage)
    static let fontOptions: [String] = {
        let families = NSFontManager.shared.availableFontFamilies
            .filter { $0 != MenuFont.system.rawValue }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return [MenuFont.system.rawValue] + families
    }()
    static let fontWeightOptions = MenuFontWeight.allCases.map(\.rawValue)

    static let themeDefaultsKey = "appearance.theme"
    /// Where the retired Accent Colour setting was saved. Spinnet has one
    /// accent, the macOS accent colour; launch removes the old value.
    static let retiredAccentDefaultsKey = "appearance.accent"
    static let menuSizeDefaultsKey = "appearance.menu-size"
    static let hubSizeDefaultsKey = "appearance.hub-size"
    static let menuItemNamesDefaultsKey = "appearance.menu-item-names"
    static let menuItemNamesOptions = MenuItemNames.allCases.map(\.rawValue)
    static let fontDefaultsKey = "appearance.font"
    static let fontWeightDefaultsKey = "appearance.font-weight"
    static let fontSizeDefaultsKey = "appearance.font-size"
    static let defaultFontSize = 13
    static let fontSizeOptions = [9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 20, 22, 24, 26, 28]

    let theme: String
    let menuSize: String
    let hubSize: Double
    let menuItemNames: String
    let font: String
    let fontWeight: String
    let fontSize: String

    init(
        theme: String = Theme.system.rawValue,
        menuSize: String = Size.medium.rawValue,
        hubSize: Double = 100,
        menuItemNames: String = MenuItemNames.iconAndName.rawValue,
        font: String = MenuFont.system.rawValue,
        fontWeight: String = MenuFontWeight.semibold.rawValue,
        fontSize: String = String(MenuAppearanceConfiguration.defaultFontSize)
    ) {
        self.theme = Theme(rawValue: theme)?.rawValue ?? Theme.system.rawValue
        self.menuSize = Self.normalizedMenuSize(menuSize)
        self.hubSize = Self.normalizedHubSize(hubSize)
        self.menuItemNames = MenuItemNames(rawValue: menuItemNames)?.rawValue ?? MenuItemNames.iconAndName.rawValue
        self.font = Self.normalizedFontFamily(font)
        self.fontWeight = MenuFontWeight(rawValue: fontWeight)?.rawValue ?? MenuFontWeight.semibold.rawValue
        self.fontSize = String(Self.normalizedFontSize(fontSize))
    }

    static func normalizedHubSize(_ value: Double) -> Double {
        guard value.isFinite else { return 100 }
        return min(max(value, hubSizeRange.lowerBound), hubSizeRange.upperBound)
    }

    static func normalizedFontSize(_ value: String) -> Int {
        guard let points = Double(value), points.isFinite else { return defaultFontSize }
        return fontSizeOptions.min { abs(Double($0) - points) < abs(Double($1) - points)
            || (abs(Double($0) - points) == abs(Double($1) - points) && $0 > $1) } ?? defaultFontSize
    }

    static func menuSizePercentage(from value: String) -> Double {
        if let legacySize = Size(rawValue: value) {
            return legacySize.percentage
        }
        guard let numericValue = Double(value), numericValue.isFinite else {
            return Size.medium.percentage
        }
        return clampedMenuSizePercentage(numericValue)
    }

    /// One size has two spellings: "Medium" and "100".
    static func isSameMenuSize(_ first: String, _ second: String) -> Bool {
        menuSizePercentage(from: first) == menuSizePercentage(from: second)
    }

    static func menuSizeValue(forPercentage percentage: Double) -> String {
        let clampedPercentage = clampedMenuSizePercentage(percentage)
        if let snapPoint = Size.allCases.first(where: {
            abs($0.percentage - clampedPercentage) < 0.5
        }) {
            return snapPoint.rawValue
        }
        return String(Int(clampedPercentage.rounded()))
    }

    static func exactMenuSizeValue(forPercentage percentage: Double) -> String {
        let clampedPercentage = clampedMenuSizePercentage(percentage)
        if clampedPercentage.rounded() == clampedPercentage {
            return String(Int(clampedPercentage))
        }
        return String(clampedPercentage)
    }

    static func menuSizePercentageText(forPercentage percentage: Double) -> String {
        let clampedPercentage = clampedMenuSizePercentage(percentage)
        if clampedPercentage.rounded() == clampedPercentage {
            return String(Int(clampedPercentage))
        }
        return String(clampedPercentage)
    }

    static func interactiveMenuSizeValue(forPercentage percentage: Double) -> String {
        menuSizeValue(forPercentage: snappedMenuSizePercentage(percentage))
    }

    static func menuSizeSnapPoint(near percentage: Double) -> Size? {
        let clampedPercentage = clampedMenuSizePercentage(percentage)
        guard let nearestSnapPoint = Size.allCases.min(by: {
            abs($0.percentage - clampedPercentage) < abs($1.percentage - clampedPercentage)
        }) else {
            return nil
        }
        return abs(nearestSnapPoint.percentage - clampedPercentage) <= menuSizeSnapDistance
            ? nearestSnapPoint
            : nil
    }

    static func snappedMenuSizePercentage(_ percentage: Double) -> Double {
        let clampedPercentage = clampedMenuSizePercentage(percentage)
        return menuSizeSnapPoint(near: clampedPercentage)?.percentage ?? clampedPercentage
    }

    private static func clampedMenuSizePercentage(_ percentage: Double) -> Double {
        guard percentage.isFinite else { return Size.medium.percentage }
        return min(
            max(percentage, menuSizeMinimumPercentage),
            menuSizeMaximumPercentage
        )
    }

    static func normalizedMenuSize(_ value: String) -> String {
        if Size(rawValue: value) != nil {
            return value
        }
        guard let numericValue = Double(value), numericValue.isFinite else {
            return Size.medium.rawValue
        }
        if numericValue < menuSizeMinimumPercentage
            || numericValue > menuSizeMaximumPercentage {
            return menuSizeValue(forPercentage: numericValue)
        }
        // Numeric input is a user-authored value. Keep it numeric even when
        // it equals a named preset; only the Slider's release path chooses
        // Small/Medium/Large through `menuSizeValue(forPercentage:)`.
        return exactMenuSizeValue(forPercentage: numericValue)
    }

    private static func normalizedFontFamily(_ font: String) -> String {
        let legacyFontMapping = [
            "Rounded": "Avenir Next", // Not localized: saved values and font family names
            "Serif": "Georgia", // Not localized: saved values and font family names
            "Monospaced": "SF Mono" // Not localized: saved values and font family names
        ]
        let candidate = legacyFontMapping[font] ?? font
        return fontOptions.contains(candidate) ? candidate : MenuFont.system.rawValue
    }

    init(defaults: UserDefaults) {
        Self.migrateMenuSize(in: defaults)
        self.init(
            theme: defaults.string(forKey: Self.themeDefaultsKey) ?? Theme.system.rawValue,
            menuSize: defaults.string(forKey: Self.menuSizeDefaultsKey) ?? Size.medium.rawValue,
            hubSize: defaults.object(forKey: Self.hubSizeDefaultsKey) as? Double ?? 100,
            menuItemNames: defaults.string(forKey: Self.menuItemNamesDefaultsKey) ?? MenuItemNames.iconAndName.rawValue,
            font: defaults.string(forKey: Self.fontDefaultsKey) ?? MenuFont.system.rawValue,
            fontWeight: defaults.string(forKey: Self.fontWeightDefaultsKey) ?? MenuFontWeight.semibold.rawValue,
            fontSize: defaults.string(forKey: Self.fontSizeDefaultsKey) ?? String(Self.defaultFontSize)
        )
    }

    func save(to defaults: UserDefaults) {
        defaults.set(theme, forKey: Self.themeDefaultsKey)
        defaults.removeObject(forKey: Self.retiredAccentDefaultsKey)
        defaults.set(menuSize, forKey: Self.menuSizeDefaultsKey)
        defaults.set(hubSize, forKey: Self.hubSizeDefaultsKey)
        defaults.set(menuItemNames, forKey: Self.menuItemNamesDefaultsKey)
        defaults.set(font, forKey: Self.fontDefaultsKey)
        defaults.set(fontWeight, forKey: Self.fontWeightDefaultsKey)
        defaults.set(fontSize, forKey: Self.fontSizeDefaultsKey)
    }

    var appearance: NSAppearance? {
        switch Theme(rawValue: theme) ?? .system {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    var showsMenuItemNames: Bool { menuItemNames != MenuItemNames.iconOnly.rawValue }

    var accentColor: NSColor { .controlAccentColor }

    static let itemCenterRadiusRatio: CGFloat = 148.0 / 213.0

    var scale: CGFloat {
        CGFloat(Self.menuSizePercentage(from: menuSize) / 100) * Self.mediumGeometryScale
    }

    /// Before #136 Menu Size ran from 50 to 200% with Medium at 150%. A
    /// saved size name keeps its name; a saved percentage keeps the Menu's
    /// size on screen, within the new range.
    ///
    /// Until 2026-12 Small and Large were 75% and 125%; they moved to the
    /// ends of the range, so a saved Small or Large keeps its size as that
    /// percentage.
    static func migrateMenuSize(in defaults: UserDefaults) {
        let version = defaults.integer(forKey: menuSizeScaleDefaultsKey)
        guard version < 3 else { return }
        defer { defaults.set(3, forKey: menuSizeScaleDefaultsKey) }
        if version < 2, let saved = defaults.string(forKey: menuSizeDefaultsKey), Size(rawValue: saved) == nil,
           let old = Double(saved), old.isFinite {
            let converted = (old / Double(mediumGeometryScale)).rounded()
            defaults.set(exactMenuSizeValue(forPercentage: converted), forKey: menuSizeDefaultsKey)
        }
        switch defaults.string(forKey: menuSizeDefaultsKey) {
        case Size.small.rawValue?: defaults.set("75", forKey: menuSizeDefaultsKey)
        case Size.large.rawValue?: defaults.set("125", forKey: menuSizeDefaultsKey)
        default: break
        }
    }

    var menuFont: MenuFont {
        MenuFont(rawValue: font)
    }

    var menuFontWeight: MenuFontWeight {
        MenuFontWeight(rawValue: fontWeight) ?? .semibold
    }

    var fontScale: CGFloat {
        CGFloat(Self.normalizedFontSize(fontSize)) / CGFloat(Self.defaultFontSize)
    }

    func titleFont(
        ofSize size: CGFloat,
        weight: MenuFontWeight? = nil
    ) -> NSFont {
        menuFont.makeFont(ofSize: size * fontScale, weight: weight ?? menuFontWeight)
    }

    var atMediumSize: MenuAppearanceConfiguration {
        MenuAppearanceConfiguration(theme: theme, menuSize: Size.medium.rawValue, hubSize: hubSize, menuItemNames: menuItemNames,
                                    font: font, fontWeight: fontWeight, fontSize: fontSize)
    }

    func layout(slotCount: Int) -> RadialMenuLayout {
        let unit = scale / Self.mediumGeometryScale
        let hubRadius = Self.mediumHubRadius * hubSize / 100
        let shift = (hubRadius - Self.mediumHubRadius) / 2
        return RadialMenuLayout(
            itemCount: max(slotCount, 1),
            innerRadius: (hubRadius - Self.hubOverlap) * unit,
            outerRadius: Self.mediumOuterRadius * unit,
            itemCenterRadius: (Self.itemCenterRadiusRatio * Self.mediumOuterRadius + shift) * unit
        )
    }

    func layout(slotCount: Int, alternateActionMode: AlternateActionMode, in usableFrame: CGRect) -> RadialMenuLayout {
        let menu = layout(slotCount: slotCount)
        return alternateActionMode == .alternateRing ? menu.fittingAlternateRing(in: usableFrame) : menu
    }
}
