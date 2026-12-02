import SwiftUI

/// Text Size: how large the Settings window's text is, as a factor of the
/// sizes its views are written at. Chosen on the Appearance page and handed
/// to every view through the environment, so a change redraws only the
/// text.
enum HostTextScale {
    static let defaultsKey = "settings.text-scale" // Not localized: a saved key
    static let options: [Double] = [1, 1.1, 1.15, 1.2, 1.25, 1.5]

    /// The offered size nearest `value`; anything unreadable is 100%.
    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return options.min { abs($0 - value) < abs($1 - value) } ?? 1
    }
}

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

/// A system font written at `size` points, drawn at the Text Size.
struct HostTextStyle: Equatable {
    var size: CGFloat
    var weight: Font.Weight?
    var design: Font.Design?
    /// Digits of one width, for figures that change in place.
    var monospacedDigit = false

    func font(scale: CGFloat) -> Font {
        let font = Font.system(size: size * scale, weight: weight, design: design)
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
    func hostFont(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil,
                  monospacedDigit: Bool = false) -> some View {
        modifier(HostFontModifier(style: HostTextStyle(size: size, weight: weight, design: design,
                                                       monospacedDigit: monospacedDigit)))
    }

    func hostFont(_ style: HostTextStyle) -> some View {
        modifier(HostFontModifier(style: style))
    }
}
