import AppKit
import SpinnetCore

enum PluginUIStyle {
    static let fieldRadius: CGFloat = 10
    static let fieldHeight: CGFloat = 28
    static let fieldVerticalInset: CGFloat = 6
    static let rowSpacing: CGFloat = 8
    static let formRowSpacing: CGFloat = 12
    static let fieldLabelGap: CGFloat = 4
    static let fieldLabel = HostStyle.Chrome.label

    static let surfaceLane: CGFloat = 8
    static let textLane: CGFloat = 16
    static let surfaceRadius: CGFloat = 14
    static let surfacePadding: CGFloat = 8
    static let inlineCodeRadius: CGFloat = 4
    static let inlineCodePadding: CGFloat = 4
    static let codeFill = HostStyle.Settings.fill

    static func quietFill(dark: Bool) -> NSColor {
        HostStyle.increaseContrast ? HostStyle.quietFill(dark ? 0.16 : 0.12) : HostStyle.Settings.fill
    }
}

extension PluginUIStyle {
    enum List {
        static let cardRadius: CGFloat = PluginUIStyle.surfaceRadius
        static let cardPadding: CGFloat = 2
        static let rowRadius: CGFloat = 12
        static let rowPadding: CGFloat = 6
        static let rowGap: CGFloat = 10
        static let iconSide: CGFloat = 18
        static let markSide: CGFloat = 16
        static let markRadius: CGFloat = 4
        static let markGap: CGFloat = 8

        static let card = HostStyle.dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, darkAlpha: 0.06)
        static let pinnedHeader = HostStyle.dynamic(light: 0xFFFFFF, dark: 0x34363E)
        static let title = HostStyle.dynamic(light: 0x1D1D1F, dark: 0xFFFFFF, darkAlpha: 0.94)
        static let secondary = HostStyle.Chrome.secondary
        static let accessory = HostStyle.Chrome.secondary
        static let header = HostStyle.Chrome.secondary
        static let icon = HostStyle.dynamic(light: 0x1D1D1F, dark: 0xA1A1A6)
        static let placeholder = HostStyle.Settings.fill
        static let skeleton = HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.12)
        static var markFill: NSColor {
            HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: HostStyle.increaseContrast ? 0.22 : 0.10,
                              darkAlpha: HostStyle.increaseContrast ? 0.28 : 0.16)
        }
        static let markCheck = NSColor.white

        static func selection(focused: Bool, dark: Bool) -> NSColor {
            focused ? HostStyle.accent.withAlphaComponent(dark ? 0.28 : 0.16)
                : NSColor.secondaryLabelColor.withAlphaComponent(dark ? 0.20 : 0.12)
        }
    }
}

extension PluginUIStyle {
    enum Grid {
        static let cellRadius: CGFloat = 10
        static let tileInset: CGFloat = 4
        static let smallTileInset: CGFloat = 2
        static let tile = HostStyle.Settings.fill
        static let mark = HostStyle.dynamic(light: 0xC25E00, dark: 0xFFA23A)
    }
}

extension PluginUIStyle {
    enum Progress {
        static let done = HostStyle.Status.done
        static let failed = HostStyle.Status.failed
        static let cancelled = HostStyle.Chrome.tertiary
        static let failedText = HostStyle.Chrome.refusedText
        static let pendingText = HostStyle.Chrome.secondary
        static let track = HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.14)
    }
}

extension PluginUIStyle {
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
