import AppKit
import XCTest
@testable import SpinnetHost

@MainActor
final class SettingsControlKitTwinTests: XCTestCase {
    func testPanelPills() throws {
        for scale: CGFloat in [1, 1.5] {
            for height: CGFloat in [26, 28, 22] {
                for prominent in [true, false] {
                    for enabled in [true, false] {
                        let title = "Install"
                        let name = "panel-pill/\(prominent ? "prominent" : "quiet")/\(height)/enabled=\(enabled)/scale=\(scale)"
                        try checkAppearance(name, scale: scale) {
                            let button = PanelPillButton(title: title, prominent: prominent, height: height, action: {})
                            button.isEnabled = enabled
                            return button
                        }
                    }
                }
            }
        }
    }

    func testPanelOutline() throws {
        for scale: CGFloat in [1, 1.5] {
            for enabled in [true, false] {
                try checkAppearance("outline/enabled=\(enabled)/scale=\(scale)", scale: scale) {
                    let button = PanelOutlineButton(title: "Configure", action: {})
                    button.isEnabled = enabled
                    return button
                }
            }
        }
    }

    func testGlassAccentPill() throws {
        for scale: CGFloat in [1, 1.5] {
            try checkAppearance("accent-pill/scale=\(scale)", scale: scale) {
                GlassAccentPillButton(title: "Enable", action: {})
            }
        }
    }

    func testPalette() throws {
        let label = "Add Slot"
        let sizes: [(CGFloat, CGFloat)] = [(16, 28), (20, 36)]
        for (iconSize, diameter) in sizes {
            for enabled in [true, false] {
                try checkAppearance("palette/\(iconSize)-in-\(diameter)/enabled=\(enabled)") {
                    let button = SettingsPaletteButton(icon: .plus, iconSize: iconSize, diameter: diameter,
                                                       label: label, action: {})
                    button.isEnabled = enabled
                    return button
                }
            }
        }
    }

    /// The link keeps its small control font at any Text Size, as the
    /// original does.
    func testRestartLink() throws {
        for scale: CGFloat in [1, 1.5] {
            try checkAppearance("restart-link/scale=\(scale)", scale: scale) {
                RestartSpinnetLinkButton(action: {})
            }
        }
    }

    func testGlassSwitch() throws {
        for scale: CGFloat in [1, 1.5] {
            for isOn in [false, true] {
                try checkAppearance("glass-switch/on=\(isOn)/scale=\(scale)", scale: scale, margin: 16) {
                    GlassStateSwitch(label: "Enable Spinnet", offTitle: "Off", onTitle: "On", isOn: isOn, onChange: { _ in })
                }
            }
        }
    }

    func testCapsuleSlider() throws {
        let range = 0.0...1.0
        for value in [0.0, 0.5, 1.0] {
            for enabled in [true, false] {
                try checkAppearance("slider/value=\(value)/enabled=\(enabled)", width: 288, compareAccessibility: false) {
                    let slider = HostCapsuleSlider(value: value, range: range, step: 0.05, onChange: { _ in })
                    slider.isEnabled = enabled
                    return slider
                }
            }
        }
    }

    func testSegments() throws {
        for titles in [["Off", "On"], ["Left", "Centre", "Right"]] {
            for scale: CGFloat in [1, 1.5] {
                for height: CGFloat in [26, 24] {
                    for width: CGFloat? in [nil, 240] {
                        for index in titles.indices {
                            let name = "segments/\(titles.count)/index=\(index)/\(height)/\(width == nil ? "fitting" : "240")/scale=\(scale)"
                            try checkAppearance(name, width: width, scale: scale) {
                                CapsuleSegmentedControl(titles: titles, selectedIndex: index, height: height, onSelect: { _ in })
                            }
                        }
                    }
                }
            }
        }
    }

    func testMenuItemIcons() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let light = try writePicture(in: folder, name: "light", hue: 0x207996)
        let dark = try writePicture(in: folder, name: "dark", hue: 0xFFA92B)
        let cases: [(String, MenuItemIcon)] = [
            ("symbol", MenuItemIcon(symbolName: "star.fill")),
            ("picture", MenuItemIcon(picture: .init(url: light, darkURL: nil, isTemplate: false))),
            ("dark-picture", MenuItemIcon(picture: .init(url: light, darkURL: dark, isTemplate: false))),
            ("template", MenuItemIcon(picture: .init(url: light, darkURL: nil, isTemplate: true)))
        ]
        let tint = HostStyle.Chrome.body
        for (name, icon) in cases {
            try checkAppearance("menu-item-icon/\(name)") {
                MenuItemIconImageView(icon: icon, side: 26, symbolPointSize: 16, tint: tint)
            }
        }
    }

    private func writePicture(in folder: URL, name: String, hue: UInt32) throws -> URL {
        let width = 24, height = 12
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
                                              bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(HostStyle.rgb(hue).cgColor)
        context.fill(CGRect(x: 2, y: 2, width: 20, height: 8))
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        let url = folder.appendingPathComponent(name).appendingPathExtension("png")
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
        return url
    }
}
