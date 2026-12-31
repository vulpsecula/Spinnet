import AppKit
import SpinnetCore
@testable import SpinnetHost

enum MenuPictures {
    struct Look: CustomStringConvertible {
        var theme = "Light"
        var liquid = true
        var reduceTransparency = false
        var increaseContrast = false
        var count = 8
        var names = "Icon and Name"
        var app = false
        var mode = RadialMenuPresentationMode.editor

        var description: String {
            [theme, liquid ? "liquid" : "plain", reduceTransparency ? "opaque" : nil, increaseContrast ? "contrast" : nil,
             "\(count)", names == "Icon and Name" ? nil : "icons", app ? "app" : nil, mode == .runtime ? "runtime" : nil]
                .compactMap { $0 }.joined(separator: "-")
        }
    }

    static let looks: [Look] = [
        Look(), Look(theme: "Dark"), Look(liquid: false), Look(theme: "Dark", liquid: false),
        Look(reduceTransparency: true), Look(theme: "Dark", reduceTransparency: true),
        Look(increaseContrast: true), Look(theme: "Dark", increaseContrast: true),
        Look(app: true), Look(theme: "Dark", app: true), Look(names: "Icon Only"),
        Look(mode: .runtime), Look(theme: "Dark", mode: .runtime)
    ] + [1, 2, 3, 4, 5, 12].map { Look(theme: $0 % 2 == 0 ? "Dark" : "Light", count: $0) }

    static func slot(_ index: Int, app: Bool) throws -> MenuSlotPresentation {
        let symbols = ["star", "music.note", "camera", "gearshape", "folder", "bolt", "globe", "keyboard"]
        let primary = ActionID("primary.\(index)"), alternate = ActionID("alternate.\(index)")
        let available: ActionAvailability = index % 8 == 3 ? .unavailable(.capabilityDenied) : .available
        let title = ["Capture Area", "Play", "A Rather Long Menu Item Name", "Off", "Files", "Run", "Search", "Keys"][index % 8]
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: [alternate]),
            primaryAction: MenuActionPresentation(actionID: primary, title: title, availability: available),
            alternateActions: [MenuActionPresentation(actionID: alternate, title: "Other", availability: .available)],
            icon: MenuItemIcon(symbolName: symbols[index % symbols.count]))
        var slot = index % 8 == 5 ? MenuSlotPresentation.empty : MenuSlotPresentation.occupied(item)
        if app { slot.appOverride = index % 2 == 0 ? .inherited : .overridden }
        return slot
    }

    static func view(_ look: Look) throws -> RadialMenuView {
        HostStyle.displayOptions = (look.reduceTransparency, look.increaseContrast)
        let slots = try (0..<look.count).map { try slot($0, app: look.app) }
        let view = RadialMenuView(slots: slots, mode: look.mode, previewCanvasDiameter: look.mode == .editor ? 560 : nil,
                                  drawsAtMenuSize: look.mode == .editor)
        // The Mac may show its desktop on an external display at 1x.
        view.layers.pixelsPerPoint = scale
        view.usesLiquidGlass = look.liquid
        view.drawsOverGlass = look.liquid
        view.applyAppearance(MenuAppearanceConfiguration(theme: look.theme, menuItemNames: look.names))
        if look.app {
            view.showEditorCentre(MenuEditorCentre(appName: "Safari", appIcon: NSImage(size: NSSize(width: 256, height: 256), flipped: false) {
                NSColor.systemOrange.setFill()
                NSBezierPath(roundedRect: $0.insetBy(dx: 24, dy: 24), xRadius: 48, yRadius: 48).fill()
                return true
            }))
        }
        return view
    }

    static let scale: CGFloat = 2

    static func context(_ size: CGSize) -> CGContext {
        // A Runtime Mode Menu is a fraction of a point larger than this.
        CGContext(data: nil, width: Int(size.width) * Int(scale), height: Int(size.height) * Int(scale), bitsPerComponent: 8,
                  bytesPerRow: Int(size.width) * Int(scale) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    }

    static func drawn(_ view: RadialMenuView, on background: NSColor) -> CGContext {
        let context = context(view.bounds.size)
        context.setFillColor(background.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        let menu = MenuCanvas(rect: CGRect(x: 0, y: 0, width: context.width / 2, height: context.height / 2), scale: scale, space: CGColorSpace(name: CGColorSpace.sRGB)!)!
        menu.draw { view.effectiveAppearance.performAsCurrentDrawingAppearance { view.draw(view.bounds) } }
        context.draw(menu.context.makeImage()!, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return context
    }

    struct Difference: CustomStringConvertible {
        var largest = 0
        var pixels = 0
        var mean = 0.0
        var place = (x: 0, y: 0)
        var description: String {
            "largest \(largest) at \(place.x),\(place.y), \(pixels) pixels over 8, mean " + String(format: "%.4f", mean)
        }
    }

    static func difference(_ a: CGContext, _ b: CGContext) -> Difference {
        precondition(a.width == b.width && a.height == b.height && a.bytesPerRow == b.bytesPerRow)
        let count = a.bytesPerRow * a.height
        let p = a.data!.bindMemory(to: UInt8.self, capacity: count), q = b.data!.bindMemory(to: UInt8.self, capacity: count)
        var result = Difference(), total = 0
        guard memcmp(p, q, count) != 0 else { return result }
        // Menu animations often change only the edges. Skip equal groups of
        // 32 pixels and keep scan order for the first maximum, including ties.
        let blockSize = 32 * 4
        var offset = 0
        while offset < count {
            let end = min(offset + blockSize, count)
            if memcmp(p + offset, q + offset, end - offset) == 0 {
                offset = end
                continue
            }
            while offset < end {
                let pixel = offset
                offset += 4
                guard memcmp(p + pixel, q + pixel, 4) != 0 else { continue }
                var most = 0
                var byte = pixel
                while byte < offset {
                    let d = abs(Int(p[byte]) - Int(q[byte]))
                    byte += 1
                    total += d
                    most = max(most, d)
                }
                if most > 8 { result.pixels += 1 }
                if most > result.largest {
                    result.largest = most
                    result.place = ((pixel % a.bytesPerRow) / 4, pixel / a.bytesPerRow)
                }
            }
        }
        result.mean = Double(total) / Double(count)
        return result
    }

    static func write(_ context: CGContext, to url: URL) throws {
        try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
    }
}
