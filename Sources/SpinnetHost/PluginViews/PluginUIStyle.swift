import AppKit
import SpinnetCore

/// The Plugin UI System's foundations (#135): controls are native and quiet.
/// Shape comes from a fill of 6–8% of the label colour (10% in Dark), never
/// a stroke; the focus ring is three points of the accent at 45%; colour
/// belongs to content and to a field's status. Increase Contrast adds a
/// border and strengthens fills.
enum PluginUIStyle {
    /// DESIGN.md: a field is a 28-high control with radius 10, its text 6
    /// from the top and bottom.
    static let fieldRadius: CGFloat = 10
    static let fieldHeight: CGFloat = 28
    static let fieldVerticalInset: CGFloat = 6
    static let buttonHeight: CGFloat = 28
    static let componentSpacing: CGFloat = 12
    static let rowSpacing: CGFloat = 8
    /// The Fields board: fields 12 apart, each under a 12-point semibold
    /// label 4 points above it.
    static let formRowSpacing: CGFloat = 12
    static let fieldLabelGap: CGFloat = 4
    static let fieldLabel = HostStyle.dynamic(light: 0x3B4050, dark: 0xFFFFFF, darkAlpha: 0.70)

    /// DESIGN.md, Host panels: content keeps two lanes and no box of its
    /// own. Surfaces (a List card, a picture, a progress card, a detail card)
    /// sit 8 in from the panel's sides and foot with radius 14 (the panel's
    /// 22 less 8); text and controls sit 16 in, and inside a surface its
    /// content sits 8 in again.
    static let surfaceLane: CGFloat = 8
    static let textLane: CGFloat = 16
    static let surfaceRadius: CGFloat = 14
    static let surfacePadding: CGFloat = 8
    /// A code block's fill, after the Text and Component Style board.
    static let inlineCodeRadius: CGFloat = 4
    static let inlineCodePadding: CGFloat = 4
    static let codeFill = HostStyle.dynamic(light: 0x162450, dark: 0xFFFFFF, lightAlpha: 0.07, darkAlpha: 0.08)

    static func quietFill(dark: Bool) -> NSColor {
        HostStyle.quietFill(HostStyle.increaseContrast ? (dark ? 0.16 : 0.12) : (dark ? 0.10 : 0.07))
    }
}

extension PluginUIStyle {
    /// A page's List, after the Plugin UI canvas's List board: rows on a card
    /// (white in Light, the region's #2A2E3A in Dark), a 16% accent selection
    /// (28% in Dark) whose contiguous rows join into one shape, 16-point
    /// marks and uppercase section headers.
    enum List {
        /// The card is a surface; its rows sit 2 in (DESIGN.md, Shapes:
        /// List card 14, 2 in → selection 12) and a row's content 6 in from
        /// its selection, so titles line up with the 16 lane.
        static let cardRadius: CGFloat = PluginUIStyle.surfaceRadius
        static let cardPadding: CGFloat = 2
        static let rowRadius: CGFloat = 12
        static let rowPadding: CGFloat = 6
        static let rowGap: CGFloat = 10
        static let iconSide: CGFloat = 18
        static let markSide: CGFloat = 16
        static let markRadius: CGFloat = 5
        static let markGap: CGFloat = 8
        static let headerTracking: CGFloat = 0.66

        /// White in Light; white at 6% in Dark (the List board in Dark).
        static let card = HostStyle.dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, darkAlpha: 0.06)
        /// Behind a section header while rows scroll under it: opaque, so
        /// they do not show through.
        static let pinnedHeader = HostStyle.dynamic(light: 0xFFFFFF, dark: 0x34363E)
        static let title = HostStyle.dynamic(light: 0x1D1D1F, dark: 0xFFFFFF, darkAlpha: 0.94)
        static let secondary = HostStyle.dynamic(light: 0x5A6070, dark: 0xFFFFFF, darkAlpha: 0.70)
        static let accessory = HostStyle.dynamic(light: 0x5A6070, dark: 0xFFFFFF, darkAlpha: 0.46)
        static let header = HostStyle.dynamic(light: 0x5A6070, dark: 0xFFFFFF, darkAlpha: 0.46)
        static let icon = HostStyle.dynamic(light: 0x2B3040, dark: 0xFFFFFF, darkAlpha: 0.70)
        static let placeholder = HostStyle.dynamic(light: 0x162450, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.10)
        static let skeleton = HostStyle.dynamic(light: 0x162450, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.12)
        static var markFill: NSColor {
            HostStyle.dynamic(light: 0x162450, dark: 0xFFFFFF, lightAlpha: HostStyle.increaseContrast ? 0.22 : 0.10,
                              darkAlpha: HostStyle.increaseContrast ? 0.28 : 0.16)
        }
        static let markCheck = HostStyle.dynamic(light: 0xFFFFFF, dark: 0x0B1020)

        /// The selection behind a row: the accent while the list has the
        /// keyboard, grey while it does not.
        static func selection(focused: Bool, dark: Bool) -> NSColor {
            focused ? HostStyle.accent.withAlphaComponent(dark ? 0.28 : 0.16)
                : NSColor.secondaryLabelColor.withAlphaComponent(dark ? 0.20 : 0.12)
        }
    }
}

extension PluginUIStyle {
    /// A page's Grid, after the Grid board.
    enum Grid {
        static let cellRadius: CGFloat = 10
        /// A tile sits 4 inside its cell, so tiles are 8 apart and their
        /// edges meet the panel's 16 lane; a cell under 40 points keeps 2.
        static let tileInset: CGFloat = 4
        static let smallTileInset: CGFloat = 2
        static let tile = HostStyle.dynamic(light: 0x162450, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.10)
        /// The small star on a cell whose item carries a mark.
        static let mark = HostStyle.dynamic(light: 0xC25E00, dark: 0xFFA23A)
    }
}

extension PluginUIStyle {
    /// A page's progress, after the Progress board.
    enum Progress {
        static let done = HostStyle.dynamic(light: 0x1E8E4A, dark: 0x34C46A)
        static let failed = HostStyle.dynamic(light: 0xD0293A, dark: 0xFF5A66)
        static let cancelled = HostStyle.dynamic(light: 0x8A90A2, dark: 0xFFFFFF, darkAlpha: 0.46)
        static let failedText = HostStyle.dynamic(light: 0xA8202F, dark: 0xFF7A84)
        static let pendingText = HostStyle.dynamic(light: 0x8A90A2, dark: 0xFFFFFF, darkAlpha: 0.46)
        static let track = HostStyle.dynamic(light: 0x162450, dark: 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.14)
    }
}

extension PluginUIStyle {
    /// The named colours a Plugin may use, after the Foundations board:
    /// one shade per appearance, dark enough to read as text on a light
    /// panel and light enough on a dark one. With Increase Contrast they
    /// are the system colours, which then resolve to their high-contrast
    /// shades. nil for the label colours, which stay the system's.
    static func namedColor(_ name: PluginPageColor.Name,
                           increaseContrast: @escaping () -> Bool = { HostStyle.increaseContrast }) -> NSColor? {
        let shades: (light: UInt32, dark: UInt32, system: NSColor)
        switch name {
        case .primary, .secondary, .tertiary, .accent: return nil
        case .blue: shades = (0x0A6CF0, 0x4AA3FF, .systemBlue)
        case .indigo: shades = (0x4F46D8, 0x8B85FF, .systemIndigo)
        case .purple: shades = (0x8A45D1, 0xBF7BFF, .systemPurple)
        case .pink: shades = (0xD6336C, 0xFF6FA3, .systemPink)
        case .red: shades = (0xD0293A, 0xFF6B6B, .systemRed)
        case .orange: shades = (0xC25E00, 0xFFA040, .systemOrange)
        case .yellow: shades = (0xA67800, 0xFFD060, .systemYellow)
        case .green: shades = (0x1E8E4A, 0x4ADE80, .systemGreen)
        case .teal: shades = (0x0B8A94, 0x4FD6D0, .systemTeal)
        case .gray: shades = (0x6B7080, 0xA0A6B8, .systemGray)
        }
        let light = HostStyle.rgb(shades.light), dark = HostStyle.rgb(shades.dark), system = shades.system
        return NSColor(name: nil) { appearance in
            if increaseContrast() {
                var resolved = system
                appearance.performAsCurrentDrawingAppearance { resolved = system.usingColorSpace(.sRGB) ?? system }
                return resolved
            }
            return appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }
}
