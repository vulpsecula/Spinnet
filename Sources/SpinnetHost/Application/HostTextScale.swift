import AppKit
import CoreText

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

/// A system font written at `size` points, drawn at the Text Size.
struct HostTextStyle: Equatable {
    var size: CGFloat
    var weight: NSFont.Weight?
    var design: NSFontDescriptor.SystemDesign?
    /// Digits of one width, for figures that change in place.
    var monospacedDigit = false
}

extension HostTextStyle {
    /// The system font at size × scale, with this weight, design and digit spacing.
    func nsFont(scale: CGFloat) -> NSFont {
        let pointSize = size * scale
        let weight = weight ?? .regular
        if design == .monospaced {
            return .monospacedSystemFont(ofSize: pointSize, weight: weight)
        }

        let systemFont = NSFont.systemFont(ofSize: pointSize, weight: weight)
        guard let design, design != .default,
              var descriptor = systemFont.fontDescriptor.withDesign(design) else {
            return monospacedDigit ? .monospacedDigitSystemFont(ofSize: pointSize, weight: weight) : systemFont
        }
        if monospacedDigit {
            let digits: [NSFontDescriptor.FeatureKey: Int] = [
                .typeIdentifier: kNumberSpacingType,
                .selectorIdentifier: kMonospacedNumbersSelector
            ]
            descriptor = descriptor.addingAttributes([.featureSettings: [digits]])
        }
        return NSFont(descriptor: descriptor, size: pointSize) ?? systemFont
    }
}
