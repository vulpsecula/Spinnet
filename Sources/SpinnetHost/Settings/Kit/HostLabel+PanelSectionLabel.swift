import AppKit

extension HostLabel {
    /// SwiftUI's panelSectionLabel(color:): 11 pt semibold, tracking 0.66,
    /// uppercased, in `color` (Chrome.tertiary by default).
    static func panelSectionLabel(_ text: String, color: NSColor = HostStyle.Chrome.tertiary) -> HostLabel {
        let label = HostLabel(text, style: HostTextStyle(size: 11, weight: .semibold), color: color)
        label.tracking = 0.66
        label.isUppercased = true
        return label
    }
}
