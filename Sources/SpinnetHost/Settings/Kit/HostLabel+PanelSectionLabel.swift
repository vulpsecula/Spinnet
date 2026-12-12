import AppKit

extension HostLabel {
    /// A group heading above a Settings card or panel section: font.body
    /// semibold (13 pt), in sentence case, in `color` (the secondary label
    /// colour by default).
    static func panelSectionLabel(_ text: String, color: NSColor = HostStyle.Chrome.secondary) -> HostLabel {
        HostLabel(text, style: HostStyle.Settings.Font.bodyStrong, color: color)
    }
}
