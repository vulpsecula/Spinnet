import AppKit
import XCTest
@testable import SpinnetHost

final class HostStyleTests: XCTestCase {
    func testTheSpringsMatchTheFoundations() {
        XCTAssertEqual(HostMotion.raise.response, 0.30)
        XCTAssertEqual(HostMotion.raise.dampingFraction, 0.80)
        XCTAssertEqual(HostMotion.settle.response, 0.22)
        XCTAssertEqual(HostMotion.settle.dampingFraction, 1.0)
        XCTAssertEqual(HostMotion.openClose.response, 0.34)
    }

    func testASettlingSpringReachesItsTargetWithoutOvershoot() throws {
        try XCTSkipIf(HostStyle.reduceMotion, "Reduce Motion replaces springs with a cross-fade")
        var spring = HostSpring(0, motion: .settle)
        spring.target = 1
        var peak: CGFloat = 0
        for _ in 0..<120 { spring.step(1.0 / 120); peak = max(peak, spring.value) }
        XCTAssertTrue(spring.isSettled)
        XCTAssertEqual(spring.value, 1)
        XCTAssertLessThanOrEqual(peak, 1.0001, "A critically damped spring never overshoots")
    }

    func testARaiseOvershootsALittle() throws {
        try XCTSkipIf(HostStyle.reduceMotion, "Reduce Motion replaces springs with a cross-fade")
        var spring = HostSpring(0, motion: .raise)
        spring.target = 1
        var peak: CGFloat = 0
        for _ in 0..<180 { spring.step(1.0 / 120); peak = max(peak, spring.value) }
        XCTAssertGreaterThan(peak, 1.005)
        XCTAssertLessThan(peak, 1.1)
    }

    /// Retargeting mid-flight keeps the velocity, so a reversed motion
    /// slows and turns instead of jumping.
    func testRetargetingKeepsTheValueAndVelocity() throws {
        try XCTSkipIf(HostStyle.reduceMotion, "Reduce Motion replaces springs with a cross-fade")
        var spring = HostSpring(0, motion: .raise)
        spring.target = 1
        for _ in 0..<6 { spring.step(1.0 / 120) }
        let value = spring.value, velocity = spring.velocity
        XCTAssertGreaterThan(velocity, 0)
        spring.target = 0
        XCTAssertEqual(spring.value, value)
        XCTAssertEqual(spring.velocity, velocity)
        spring.step(1.0 / 120)
        XCTAssertGreaterThan(spring.value, value, "It keeps moving outward for a moment before turning back")
    }

    func testEveryGlassHasItsCanvasRadius() {
        XCTAssertEqual(HostGlass.key.cornerRadius, 10)
        XCTAssertEqual(HostGlass.selectedKey.cornerRadius, 16)
        XCTAssertEqual(HostGlass.panel.cornerRadius, 22)
        XCTAssertEqual(HostGlass.sheet.cornerRadius, 22)
        XCTAssertEqual(HostGlass.chip.cornerRadius, 12)
        XCTAssertTrue(HostGlass.key.shadows(dark: false).isEmpty, "Resting keys cast no shadow")
        XCTAssertEqual(HostGlass.selectedKey.shadows(dark: true).count, 2)
    }

    /// The functional icons are glyphs of the bundled Phosphor fonts; a
    /// missing font would draw every one of them as a blank box.
    func testPhosphorFontsLoad() {
        for weight in [PhosphorIcon.Weight.regular, .bold, .fill] {
            XCTAssertNotNil(PhosphorIcon.gearSix.weight(weight).outline(size: 16), weight.rawValue)
        }
    }

    /// Each dot of a three-dot icon weighs the same, and the chevrons of a
    /// pop-up mirror each other, at every size and scale the Host uses.
    func testRepeatedPartsOfAnIconLookAlike() throws {
        for scale in [1, 2] {
            for size in stride(from: CGFloat(11), through: 20, by: 1) {
                for asImage in [false, true] {
                    let id = "\(size) at \(scale)x, image: \(asImage)"
                    let dots = try ink(.dotsThree, size: size, scale: scale, asImage: asImage)
                    let columns = (0..<dots[0].count).map { x in dots.reduce(0) { $0 + $1[x] } }
                    // Small dots' soft edges touch, so split by the dots' distance.
                    let pitch = Int((size * CGFloat(scale) * 272 / 1024).rounded())
                    let first = try XCTUnwrap(columns.firstIndex { $0 > 0 }, id)
                    let runs = (0..<3).map { columns[(first + $0 * pitch)..<(first + ($0 + 1) * pitch)].reduce(0, +) }
                    XCTAssertEqual(runs.reduce(0, +), columns.reduce(0, +), id)
                    XCTAssertLessThanOrEqual((runs.max() ?? 0) - (runs.min() ?? 0), 12, "\(id): \(runs)")

                    let rows = try ink(.caretUpDown, size: size, scale: scale, asImage: asImage).map { $0.reduce(0, +) }
                    let chevrons = rows.split(separator: 0).map(Array.init)
                    XCTAssertEqual(chevrons.count, 2, id)
                    for (up, down) in zip(chevrons.first ?? [], (chevrons.last ?? []).reversed()) {
                        XCTAssertLessThanOrEqual(abs(up - down), 24, "\(id): \(chevrons)")
                    }
                }
            }
        }
    }

    /// An icon whose outline is symmetric is drawn symmetric: neither half,
    /// nor one arrow of a pair, looks bolder than the other. The icons are
    /// read from the source, so a new one is checked as well.
    func testSymmetricIconsAreDrawnSymmetric() throws {
        let source = try hostSource("Application/PhosphorIcon.swift")
        let pattern = try NSRegularExpression(pattern: #"static let (\w+) = PhosphorIcon\(codepoint: 0x(\w+)(?:, weight: \.(\w+))?\)"#)
        let icons: [(name: String, icon: PhosphorIcon)] = try pattern.matches(in: source, range: NSRange(source.startIndex..., in: source)).map { match in
            func group(_ index: Int) -> String? { Range(match.range(at: index), in: source).map { String(source[$0]) } }
            let weight: PhosphorIcon.Weight = group(3) == "bold" ? .bold : group(3) == "fill" ? .fill : .regular
            return (try XCTUnwrap(group(1)), PhosphorIcon(codepoint: try XCTUnwrap(UInt32(group(2) ?? "", radix: 16)), weight: weight))
        }
        XCTAssertGreaterThan(icons.count, 70)
        let turns = [(name: "left and right", x: true, y: false), (name: "top and bottom", x: false, y: true),
                     (name: "half a turn", x: true, y: true)]
        var checked: Set<String> = []
        for (name, icon) in icons {
            // What the font draws, rather than what the Host makes of it.
            let large = try ink(side: 256, scale: 1) { context in
                context.translateBy(x: 8, y: 40)
                context.addPath(try XCTUnwrap(icon.outline(size: 240), name).path)
                context.fillPath()
            }
            let even = turns.filter { unevenness(large, x: $0.x, y: $0.y) < 0.02 }
            guard !even.isEmpty else { continue }
            checked.insert(name)
            for scale in [1, 2] {
                for size in stride(from: CGFloat(9), through: 24, by: 1) {
                    let small = try ink(icon, size: size, scale: scale, side: 28, asImage: false)
                    for (kind, x, y) in even {
                        XCTAssertLessThan(unevenness(small, x: x, y: y), 0.1, "\(name), \(size) at \(scale)x, \(kind)")
                    }
                }
            }
        }
        XCTAssertTrue(checked.isSuperset(of: ["arrowsClockwise", "arrowCircleUp", "gearSix", "plus", "trash", "x"]), "\(checked.sorted())")
    }

    /// Drawing an icon as text brings the uneven strokes back, so nothing but
    /// `PhosphorIcon` reaches the icon fonts.
    func testOnlyPhosphorIconReachesTheIconFonts() throws {
        // The second keeps the fonts out of the Menu's typefaces.
        let allowed: Set<String> = ["PhosphorIcon.swift", "MenuAppearanceConfiguration.swift"]
        let files = try XCTUnwrap(FileManager.default.enumerator(at: hostSources, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" && !allowed.contains(file.lastPathComponent) {
            XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("\"Phosphor"),
                           "\(file.lastPathComponent): draw the icon with HostIconView or PhosphorIcon.image(size:color:)")
        }
    }

    /// Every stroke of a translucent icon has the one tint, where its fill
    /// and its edge overlap as well.
    func testATranslucentIconHasOneTint() throws {
        for asImage in [false, true] {
            let solid = try ink(.checkCircle, size: 20, scale: 2, asImage: asImage)
            let faded = try ink(.checkCircle, size: 20, scale: 2, color: .black.withAlphaComponent(0.4), asImage: asImage)
            XCTAssertEqual(solid.joined().max(), 255)
            for (full, part) in zip(solid.joined(), faded.joined()) {
                XCTAssertEqual(Double(part), Double(full) * 0.4, accuracy: 4)
            }
        }
    }

    private var hostSources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/SpinnetHost", isDirectory: true)
    }

    private func hostSource(_ path: String) throws -> String {
        try String(contentsOf: hostSources.appendingPathComponent(path), encoding: .utf8)
    }

    /// How much of the ink differs from the ink mirrored about its middle.
    private func unevenness(_ ink: [[Int]], x mirrorsX: Bool, y mirrorsY: Bool) -> Double {
        var total = 0, sumX = 0, sumY = 0
        for (y, row) in ink.enumerated() {
            for (x, alpha) in row.enumerated() where alpha > 0 { total += alpha; sumX += alpha * x; sumY += alpha * y }
        }
        guard total > 0 else { return 1 }
        // The middle is a pixel's edge or a pixel's middle.
        let middleX = Int((2 * Double(sumX) / Double(total)).rounded()), middleY = Int((2 * Double(sumY) / Double(total)).rounded())
        var difference = 0
        for (y, row) in ink.enumerated() {
            for (x, alpha) in row.enumerated() {
                let otherX = mirrorsX ? middleX - x : x, otherY = mirrorsY ? middleY - y : y
                let other = ink.indices.contains(otherY) && row.indices.contains(otherX) ? ink[otherY][otherX] : 0
                difference += abs(alpha - other)
            }
        }
        return Double(difference) / Double(total)
    }

    /// The icon's alpha, row by row, drawn in a square as a view or as an
    /// image.
    private func ink(_ icon: PhosphorIcon, size: CGFloat, scale: Int, side: Int = 24, color: NSColor = .black,
                     asImage: Bool) throws -> [[Int]] {
        try ink(side: side, scale: scale) { _ in
            if asImage {
                let origin = ((CGFloat(side) - size) / 2).rounded()
                icon.image(size: size, color: color).draw(in: NSRect(x: origin, y: origin, width: size, height: size))
            } else {
                let view = HostIconView(icon, size: size, color: color)
                view.frame = NSRect(x: 0, y: 0, width: side, height: side)
                view.draw(view.bounds)
            }
        }
    }

    private func ink(side: Int, scale: Int, draw: (CGContext) throws -> Void) throws -> [[Int]] {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side * scale, pixelsHigh: side * scale, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let context = try XCTUnwrap(NSGraphicsContext.current?.cgContext)
        // As on screen, where macOS thickens what is drawn as text.
        context.setAllowsFontSmoothing(true)
        context.setShouldSmoothFonts(true)
        try draw(context)
        NSGraphicsContext.current?.flushGraphics()
        let data = try XCTUnwrap(bitmap.bitmapData)
        return (0..<side * scale).map { y in
            (0..<side * scale).map { x in
                let alpha = Int(data[y * bitmap.bytesPerRow + x * 4 + 3])
                return alpha < 3 ? 0 : alpha
            }
        }
    }
}
