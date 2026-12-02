import AppKit
import SwiftUI

private struct HostTextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// The Settings window's Text Size; 1 everywhere else.
    var hostTextScale: CGFloat {
        get { self[HostTextScaleKey.self] }
        set { self[HostTextScaleKey.self] = newValue }
    }
}

extension HostTextStyle {
    func font(scale: CGFloat) -> Font {
        let font = Font.system(size: size * scale, weight: weight?.swiftUIWeight, design: design?.swiftUIDesign)
        return monospacedDigit ? font.monospacedDigit() : font
    }
}

private struct HostFontModifier: ViewModifier {
    @Environment(\.hostTextScale) private var scale
    let style: HostTextStyle

    func body(content: Content) -> some View {
        content.font(style.font(scale: scale))
    }
}

extension View {
    /// The system font at `size` points, scaled by the Settings window's
    /// Text Size.
    func hostFont(size: CGFloat, weight: NSFont.Weight? = nil, design: NSFontDescriptor.SystemDesign? = nil,
                  monospacedDigit: Bool = false) -> some View {
        modifier(HostFontModifier(style: HostTextStyle(size: size, weight: weight, design: design,
                                                       monospacedDigit: monospacedDigit)))
    }

    func hostFont(_ style: HostTextStyle) -> some View {
        modifier(HostFontModifier(style: style))
    }
}

private extension NSFont.Weight {
    var swiftUIWeight: Font.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        default: return .regular
        }
    }
}

private extension NSFontDescriptor.SystemDesign {
    var swiftUIDesign: Font.Design {
        switch self {
        case .monospaced: return .monospaced
        case .rounded: return .rounded
        case .serif: return .serif
        default: return .default
        }
    }
}
