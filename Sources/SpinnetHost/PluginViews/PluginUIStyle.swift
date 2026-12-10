import AppKit
import SpinnetCore

/// The Plugin UI System's foundations (#135): controls are native and quiet.
/// Shape comes from a fill of 6–8% of the label colour (10% in Dark), never
/// a stroke; the focus ring is three points of the accent at 45%; colour
/// belongs to content and to a field's status. Increase Contrast adds a
/// border and strengthens fills.
enum PluginUIStyle {
    static let fieldRadius: CGFloat = 9
    static let fieldHeight: CGFloat = 30
    static let buttonHeight: CGFloat = 28
    static let componentSpacing: CGFloat = 12
    static let rowSpacing: CGFloat = 8

    static func quietFill(dark: Bool) -> NSColor {
        HostStyle.quietFill(HostStyle.increaseContrast ? (dark ? 0.16 : 0.12) : (dark ? 0.10 : 0.07))
    }
}
