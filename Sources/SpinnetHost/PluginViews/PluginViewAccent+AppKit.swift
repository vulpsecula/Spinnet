import AppKit
import SpinnetCore

extension PluginViewAccent {
    /// The same shade as the page's named colour of that name (the
    /// Foundations board).
    var nsColor: NSColor {
        PluginPageColor.Name(rawValue: rawValue).flatMap { PluginUIStyle.namedColor($0) } ?? .systemGray
    }

    /// The status line's shade, after the Fields board: deeper than
    /// `nsColor` in Light, so 12-point text keeps 4.5:1 on the tinted box.
    var statusColor: NSColor {
        guard let light = Self.lightStatusShades[self] else { return nsColor }
        let base = nsColor, shade = HostStyle.rgb(light)
        return NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return dark || HostStyle.increaseContrast ? base : shade
        }
    }

    static let lightStatusShades: [PluginViewAccent: UInt32] = [
        .blue: 0x0B5FD0, .indigo: 0x4338CA, .purple: 0x7A37BD, .pink: 0xBE185D, .red: 0xB91C1C,
        .orange: 0x9A4A00, .green: 0x166534, .teal: 0x0F6E78, .gray: 0x565B6A
    ]
}
