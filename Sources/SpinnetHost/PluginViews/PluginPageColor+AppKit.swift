import AppKit
import SpinnetCore

// Component Styles, icons, images and Progress on a page (Plugin API
// the current interface, #81). A style applies to the component that carries it only;
// the Host's fields, buttons, Collection and chrome keep their native look,
// focus rings and colours.

extension PluginPageColor {
    /// The colour as drawn: a fixed sRGB value, a system colour that follows
    /// the appearance and Increase Contrast, or one value per appearance.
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
                // The Foundations board's shades (PluginUIStyle.namedColor).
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
