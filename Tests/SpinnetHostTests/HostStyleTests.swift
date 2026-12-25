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

    /// A path the reader cannot follow would leave its icon blank, and one it
    /// misreads would leave the 24-unit grid.
    func testEveryIconIsDrawnInsideItsSquare() throws {
        for icon in try everyIcon() {
            for icon in [icon, icon.solid] {
                let box = try XCTUnwrap(icon.outline(size: 24), icon.name).boundingBoxOfPath
                XCTAssertTrue(CGRect(x: 0, y: 0, width: 24, height: 24).contains(box), "\(icon.name): \(box)")
                XCTAssertGreaterThan(max(box.width, box.height), 7, icon.name)
            }
        }
    }

    /// Arcs, mirrored curves, and numbers that run into each other.
    func testSVGPathsAreRead() throws {
        let circle = try XCTUnwrap(SVGPath.path("M2 12a10 10 0 1 0 20 0a10 10 0 1 0-20 0Z")).boundingBoxOfPath
        for (edge, expected) in zip([circle.minX, circle.minY, circle.maxX, circle.maxY], [2, 2, 22, 22] as [CGFloat]) {
            XCTAssertEqual(edge, expected, accuracy: 0.01)
        }
        XCTAssertEqual(SVGPath.path("M1.5.5-2 3"), SVGPath.path("M 1.5 0.5 L -2 3"))
        XCTAssertEqual(SVGPath.path("m1 1h2v2l1 1"), SVGPath.path("M1 1H3V3L4 4"))
        XCTAssertEqual(SVGPath.path("M0 0C0 1 1 2 2 2s2 1 2 2"), SVGPath.path("M0 0C0 1 1 2 2 2C3 2 4 3 4 4"))
        XCTAssertNil(SVGPath.path("M1"))
        XCTAssertNil(SVGPath.path("M0 0Q1 1 2 2"))
    }

    /// Read from the source, so a new icon is checked as well.
    private func everyIcon() throws -> [LucideIcon] {
        let lines = try hostSource("Application/LucideIcon.swift").split(separator: "\n").filter { $0.contains(" = LucideIcon(\"") }
        XCTAssertGreaterThan(lines.count, 60)
        return lines.map { line in
            let texts = line.split(separator: "\"", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) }
            return LucideIcon(name: texts[0], paths: Array(texts.dropFirst()))
        }
    }

    /// Each dot of a three-dot icon weighs the same, and the chevrons of a
    /// pop-up mirror each other, at every size and scale the Host uses.
    func testRepeatedPartsOfAnIconLookAlike() throws {
        for scale in [1, 2] {
            for size in stride(from: CGFloat(11), through: 20, by: 1) {
                for asImage in [false, true] {
                    let id = "\(size) at \(scale)x, image: \(asImage)"
                    let dots = try ink(.ellipsis, size: size, scale: scale, asImage: asImage)
                    let columns = (0..<dots[0].count).map { x in dots.reduce(0) { $0 + $1[x] } }
                    // Small dots' soft edges touch, so split by the dots' distance.
                    let pitch = Int((size * CGFloat(scale) * 7 / 24).rounded())
                    let first = try XCTUnwrap(columns.firstIndex { $0 > 0 }, id)
                    let runs = (0..<3).map { columns[(first + $0 * pitch)..<(first + ($0 + 1) * pitch)].reduce(0, +) }
                    XCTAssertEqual(runs.reduce(0, +), columns.reduce(0, +), id)
                    XCTAssertLessThanOrEqual((runs.max() ?? 0) - (runs.min() ?? 0), 12, "\(id): \(runs)")

                    let rows = try ink(.chevronsUpDown, size: size, scale: scale, asImage: asImage).map { $0.reduce(0, +) }
                    let drawn = Array(rows.drop { $0 == 0 }.reversed().drop { $0 == 0 })
                    XCTAssertLessThan(drawn[drawn.count / 2], drawn.max().map { $0 / 2 } ?? 0, "\(id): \(drawn)")
                    for (up, down) in zip(drawn, drawn.reversed()) {
                        XCTAssertLessThanOrEqual(abs(up - down), 24, "\(id): \(drawn)")
                    }
                }
            }
        }
    }

    /// An icon whose outline is symmetric is drawn symmetric: neither half,
    /// nor one arrow of a pair, looks bolder than the other.
    func testSymmetricIconsAreDrawnSymmetric() throws {
        let icons = try everyIcon().flatMap { [(name: $0.name, icon: $0), (name: "\($0.name), solid", icon: $0.solid)] }
        let turns = [(name: "left and right", x: true, y: false), (name: "top and bottom", x: false, y: true),
                     (name: "half a turn", x: true, y: true)]
        var checked: Set<String> = []
        for (name, icon) in icons {
            // What Lucide draws, before its middle falls on a pixel.
            let large = try ink(side: 256, scale: 1) { context in
                context.translateBy(x: 8, y: 40)
                context.addPath(try XCTUnwrap(icon.outline(size: 240), name))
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
        XCTAssertTrue(checked.isSuperset(of: ["ellipsis", "circle-arrow-up, solid", "settings", "plus", "trash-2", "x"]), "\(checked.sorted())")
    }

    /// Every stroke of a translucent icon has the one tint, where its fill
    /// and its edge overlap as well.
    func testATranslucentIconHasOneTint() throws {
        for asImage in [false, true] {
            let solid = try ink(.circleCheck.solid, size: 20, scale: 2, asImage: asImage)
            let faded = try ink(.circleCheck.solid, size: 20, scale: 2, color: .black.withAlphaComponent(0.4), asImage: asImage)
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
    private func ink(_ icon: LucideIcon, size: CGFloat, scale: Int, side: Int = 24, color: NSColor = .black,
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
