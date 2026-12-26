import AppKit
import CoreText

enum HostTextScale {
    static let defaultsKey = "settings.text-scale" // Not localized: a saved key
    static let options: [Double] = [1, 1.1, 1.15, 1.2, 1.25, 1.5]

    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return options.min { abs($0 - value) < abs($1 - value) } ?? 1
    }
}

struct HostTextStyle: Equatable {
    var size: CGFloat
    var weight: NSFont.Weight?
    var design: NSFontDescriptor.SystemDesign?
    var monospacedDigit = false
}

extension HostTextStyle {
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
