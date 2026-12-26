import AppKit
import SpinnetCore

extension PluginPageColor {
    var nsColor: NSColor {
        switch self {
        case let .rgb(red, green, blue, alpha):
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        case .named(let name):
            switch name {
            case .primary: return .labelColor
            case .secondary: return .secondaryLabelColor
            case .tertiary: return .tertiaryLabelColor
            case .accent: return .controlAccentColor
            case .blue, .indigo, .purple, .pink, .red, .orange, .yellow, .green, .teal, .gray:
                return PluginUIStyle.namedColor(name) ?? .labelColor
            }
        case let .appearance(light, dark):
            let lightColor = light.nsColor, darkColor = dark.nsColor
            return NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkColor : lightColor
            }
        }
    }
}
