import CoreGraphics
import Foundation
import SpinnetTestSupport
import XCTest
import simd
@testable import SpinnetHost

final class HubCapTests: XCTestCase {
    func testSafari() throws { try checkRealIcon("safari") }
    func testXcode() throws { try checkRealIcon("xcode") }
    func testTerminal() throws { try checkRealIcon("terminal") }

    func testSolidBackground() throws {
        let background = SIMD3<Double>(54, 98, 171)
        let circle = self.circle(atX:y:)
        let icon = try syntheticIcon(background: { _ in background }, subject: circle)
        let cap = HubCapExtractor.cap(for: icon)

        XCTAssertFalse(cap.isFallback)
        guard case let .solid(fill) = cap.fill else { return XCTFail("Expected a solid fill") }
        try assertColor(fill, near: background, tolerance: 2)
        let subject = try raster(cap.subject, size: 256)
        let expected = (0..<(256 * 256)).map {
            circle((Double($0 % 256) + 0.5) / 256, (Double($0 / 256) + 0.5) / 256)
        }
        XCTAssertGreaterThanOrEqual(iou(mask(subject), expected), 0.97)
        XCTAssertEqual(cap.subject.width, icon.width)
        XCTAssertEqual(cap.subject.height, icon.height)
        XCTAssertEqual(cap.subject.alphaInfo, .premultipliedLast)
        XCTAssertEqual(cap.subject.bitsPerPixel, 32)
    }

    func testVerticalGradient() throws {
        let top = SIMD3<Double>(55, 112, 200)
        let bottom = SIMD3<Double>(175, 194, 245)
        let icon = try syntheticIcon(background: { top + $0 * (bottom - top) }, subject: circle(atX:y:))
        let cap = HubCapExtractor.cap(for: icon)

        XCTAssertFalse(cap.isFallback)
        guard case let .linear(stops, start, end) = cap.fill else { return XCTFail("Expected a gradient fill") }
        XCTAssertEqual(stops.map(\.location), [0, 1])
        let runsDownward = start.y < end.y
        try assertColor(stops[0].color, near: runsDownward ? top : bottom, tolerance: 3)
        try assertColor(stops[1].color, near: runsDownward ? bottom : top, tolerance: 3)
        XCTAssertEqual(start.x, 0.5, accuracy: 0.005)
        XCTAssertEqual(end.x, 0.5, accuracy: 0.005)
        XCTAssertEqual(min(start.y, end.y), 0.03125, accuracy: 0.005)
        XCTAssertEqual(max(start.y, end.y), 0.96875, accuracy: 0.005)
    }

    func testNoisyBodyFallsBack() throws {
        var state: UInt32 = 0xAC153
        let icon = try syntheticIcon(background: { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return SIMD3(Double((state >> 24) & 255), Double((state >> 16) & 255), Double((state >> 8) & 255))
        })
        let cap = HubCapExtractor.cap(for: icon)

        XCTAssertTrue(cap.isFallback)
        XCTAssertTrue(cap.subject === icon)
        guard case let .solid(fill) = cap.fill else { return XCTFail("Expected the median edge color") }
        try assertColor(fill, near: SIMD3(repeating: 127.5), tolerance: 7)
    }

    func testFullBleedFallsBack() throws {
        let background = SIMD3<Double>(60, 150, 180)
        let icon = try syntheticIcon(fullBleed: true, background: { _ in background }, subject: circle(atX:y:))
        let cap = HubCapExtractor.cap(for: icon)

        XCTAssertTrue(cap.isFallback)
        XCTAssertTrue(cap.subject === icon)
        XCTAssertEqual(cap.subjectBounds, CGRect(x: 0, y: 0, width: 1, height: 1))
        guard case let .solid(fill) = cap.fill else { return XCTFail("Expected a solid fill") }
        try assertColor(fill, near: background, tolerance: 0.1)
    }

    func testSmallSubjectFallsBack() throws {
        let icon = try syntheticIcon(background: { _ in SIMD3(54, 98, 171) }) { x, y in
            hypot(x - 0.5, y - 0.5) < 0.05
        }
        XCTAssertTrue(HubCapExtractor.cap(for: icon).isFallback)
    }

    func testSpinnetResourceAndCSSGradient() throws {
        let cap = try XCTUnwrap(HubCapExtractor.spinnet())
        XCTAssertFalse(cap.isFallback)
        XCTAssertEqual(cap.subject.width, 512)
        XCTAssertEqual(cap.subject.height, 512)
        XCTAssertEqual(cap.subjectBounds, bounds(try raster(cap.subject, size: 512), size: 512))
        guard case let .linear(stops, start, end) = cap.fill else { return XCTFail("Expected a gradient fill") }
        XCTAssertEqual(stops.map(\.location), [0, 0.5, 1])
        for (stop, expected) in zip(stops, [SIMD3<Double>(0xDA, 0xE9, 0xFD), SIMD3(0xA6, 0xCA, 0xFD),
                                           SIMD3(0x7F, 0xB4, 0xFD)]) {
            try assertColor(stop.color, near: expected, tolerance: 0.001)
        }
        XCTAssertEqual(atan2(end.x - start.x, start.y - end.y) * 180 / .pi, 161, accuracy: 0.0001)
        XCTAssertEqual(gradientLocation(at: CGPoint(x: 0, y: 0), from: start, to: end), 0, accuracy: 0.0001)
        XCTAssertEqual(gradientLocation(at: CGPoint(x: 1, y: 1), from: start, to: end), 1, accuracy: 0.0001)
    }

    func testFillEqualityComparesEveryStop() throws {
        let fill = try XCTUnwrap(HubCapExtractor.spinnet()).fill
        guard case let .linear(stops, start, end) = fill else { return XCTFail("Expected a gradient fill") }

        XCTAssertEqual(fill, .linear(stops: stops, start: start, end: end))
        XCTAssertNotEqual(fill, .linear(stops: Array(stops.dropLast()), start: start, end: end))
        XCTAssertNotEqual(fill, .linear(stops: stops, start: end, end: start))
        var updated = stops
        updated[1].location = 0.4
        XCTAssertNotEqual(fill, .linear(stops: updated, start: start, end: end))
        updated = stops
        updated[1].color = stops[0].color
        XCTAssertNotEqual(fill, .linear(stops: updated, start: start, end: end))
    }

    func testCacheHitsRefreshRecencyAndEvictLeastRecentlyUsed() throws {
        let icon = try fixture("terminal512")
        let cache = HubCapCache(capacity: 2)
        let first = try XCTUnwrap(cache.cap(forBundleIdentifier: "first") { icon })
        XCTAssertNotNil(cache.cap(forBundleIdentifier: "second") { icon })
        let cached = try XCTUnwrap(cache.cap(forBundleIdentifier: "first") {
            XCTFail("A hit must skip icon loading")
            return nil
        })
        XCTAssertTrue(first.subject === cached.subject)
        XCTAssertNotNil(cache.cap(forBundleIdentifier: "third") { icon })
        XCTAssertNotNil(cache.cap(forBundleIdentifier: "first") { nil })
        XCTAssertNil(cache.cap(forBundleIdentifier: "second") { nil })
        XCTAssertNotNil(cache.cap(forBundleIdentifier: "second") { icon })
        cache.removeAll()
        XCTAssertNil(cache.cap(forBundleIdentifier: "second") { nil })
        XCTAssertNil(cache.cap(forBundleIdentifier: "first") { nil })
    }

    func testClearDuringIconLoadPreventsStaleCacheEntry() throws {
        let icon = try fixture("terminal512")
        let cache = HubCapCache()
        XCTAssertNotNil(cache.cap(forBundleIdentifier: "app") {
            cache.removeAll()
            return icon
        })
        XCTAssertNil(cache.cap(forBundleIdentifier: "app") { nil })
    }

    func testSafariExtractionTiming() throws {
        try XCTSkipIf(SlowTests.skipped, SlowTests.reason)
        let icon = try fixture("safari512")
        let clock = ContinuousClock()
        let start = clock.now
        for _ in 0..<20 {
            XCTAssertFalse(HubCapExtractor.cap(for: icon).isFallback)
        }
        let elapsed = start.duration(to: clock.now).components
        let average = (Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15) / 20
        print(String(format: "Safari Hub cap extraction averaged %.2f ms over 20 runs", average))
        #if !DEBUG
        XCTAssertLessThan(average, 20)
        #endif
    }

    private func checkRealIcon(_ name: String) throws {
        let icon = try fixture("\(name)512")
        let cap = HubCapExtractor.cap(for: icon)
        XCTAssertFalse(cap.isFallback, name)
        XCTAssertEqual(cap.subject.width, 512)
        XCTAssertEqual(cap.subject.height, 512)
        let subject = try raster(cap.subject, size: 256)
        let reference = try raster(fixture("\(name)-subject"), size: 256)
        XCTAssertGreaterThanOrEqual(iou(mask(subject), mask(reference)), 0.80, name)
        XCTAssertEqual(cap.subjectBounds, bounds(try raster(cap.subject, size: 512), size: 512), name)

        for (x, y) in [(0, 0), (255, 0), (0, 255), (255, 255), (1, 128), (254, 128), (46, 46), (209, 209)] {
            XCTAssertEqual(subject[(y * 256 + x) * 4 + 3], 0, "\(name) at (\(x), \(y))")
        }

        let original = try raster(icon, size: 512)
        for diagonal in [Array(0..<512), Array((0..<512).reversed())] {
            let edge = try XCTUnwrap(diagonal.firstIndex(where: { original[($0 * 512 + $0) * 4 + 3] == 255 }))
            // Sample just inside the decorative rim along the corner diagonal.
            let xy = diagonal[edge + 24]
            let offset = (xy * 512 + xy) * 4
            let point = CGPoint(x: (Double(xy) + 0.5) / 512, y: (Double(xy) + 0.5) / 512)
            let sourceRGB = SIMD3(Double(original[offset]), Double(original[offset + 1]), Double(original[offset + 2]))
            let actualRGB = try fillColor(cap.fill, at: point)
            XCTAssertLessThanOrEqual(simd_distance(lab(sourceRGB), lab(actualRGB)), 12, "\(name) at \(point)")
        }
    }

    private func fixture(_ name: String) throws -> CGImage {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/HubCap", isDirectory: true)
        let url = fixtures.appendingPathComponent(name).appendingPathExtension("png")
        let provider = try XCTUnwrap(CGDataProvider(url: url as CFURL), url.path)
        return try XCTUnwrap(CGImage(pngDataProviderSource: provider, decode: nil,
                                     shouldInterpolate: true, intent: .defaultIntent), url.path)
    }

    private func circle(atX x: Double, y: Double) -> Bool {
        hypot(x - 0.43, y - 0.58) < 0.24
    }

    private func syntheticIcon(fullBleed: Bool = false, background: (Double) -> SIMD3<Double>,
                               subject: (Double, Double) -> Bool = { _, _ in false }) throws -> CGImage {
        let size = 512, inset = 16.0 / 512, radius = 0.20
        let halfExtent = 0.5 - inset
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for y in 0..<size {
            let v = (Double(y) + 0.5) / Double(size)
            for x in 0..<size {
                let u = (Double(x) + 0.5) / Double(size)
                let dx = max(0, abs(u - 0.5) - (halfExtent - radius))
                let dy = max(0, abs(v - 0.5) - (halfExtent - radius))
                guard fullBleed || hypot(dx, dy) < radius else { continue }
                let rgb = subject(u, v) ? SIMD3(repeating: 255) : background((v - inset) / (1 - 2 * inset))
                let i = (y * size + x) * 4
                pixels[i] = UInt8(rgb.x.rounded())
                pixels[i + 1] = UInt8(rgb.y.rounded())
                pixels[i + 2] = UInt8(rgb.z.rounded())
                pixels[i + 3] = 255
            }
        }
        let provider = try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData))
        return try XCTUnwrap(CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                                     bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                                         .union(.byteOrder32Big),
                                     provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
    }

    private func raster(_ image: CGImage, size: Int) throws -> [UInt8] {
        let context = try XCTUnwrap(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                             bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                                 | CGBitmapInfo.byteOrder32Big.rawValue))
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                         count: size * size * 4))
    }

    private func bounds(_ rgba: [UInt8], size: Int) -> CGRect {
        let points = stride(from: 3, to: rgba.count, by: 4).enumerated().compactMap { index, offset in
            rgba[offset] > 25 ? (x: index % size, y: index / size) : nil
        }
        guard let left = points.map(\.x).min(), let right = points.map(\.x).max(),
              let top = points.map(\.y).min(), let bottom = points.map(\.y).max() else { return .zero }
        let scale = Double(size)
        return CGRect(x: Double(left) / scale, y: Double(top) / scale,
                      width: Double(right - left + 1) / scale, height: Double(bottom - top + 1) / scale)
    }

    private func mask(_ rgba: [UInt8]) -> [Bool] {
        stride(from: 3, to: rgba.count, by: 4).map { rgba[$0] > 127 }
    }

    private func iou(_ lhs: [Bool], _ rhs: [Bool]) -> Double {
        var intersection = 0, union = 0
        for (left, right) in zip(lhs, rhs) {
            if left && right { intersection += 1 }
            if left || right { union += 1 }
        }
        return Double(intersection) / Double(union)
    }

    private func assertColor(_ color: CGColor, near expected: SIMD3<Double>, tolerance: Double,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let actual = try rgb(color)
        for channel in 0..<3 {
            XCTAssertEqual(actual[channel], expected[channel], accuracy: tolerance, file: file, line: line)
        }
    }

    private func fillColor(_ fill: HubCap.Fill, at point: CGPoint) throws -> SIMD3<Double> {
        switch fill {
        case let .solid(color):
            return try rgb(color)
        case let .linear(stops, start, end):
            XCTAssertEqual(stops.map(\.location), [0, 1])
            let first = try rgb(XCTUnwrap(stops.first?.color))
            let last = try rgb(XCTUnwrap(stops.last?.color))
            let location = min(1, max(0, gradientLocation(at: point, from: start, to: end)))
            return first + location * (last - first)
        }
    }

    private func gradientLocation(at point: CGPoint, from start: CGPoint, to end: CGPoint) -> Double {
        let dx = end.x - start.x, dy = end.y - start.y
        return ((point.x - start.x) * dx + (point.y - start.y) * dy) / (dx * dx + dy * dy)
    }

    private func rgb(_ color: CGColor) throws -> SIMD3<Double> {
        let components = try XCTUnwrap(color.components)
        XCTAssertEqual(components.count, 4)
        return 255 * SIMD3(Double(components[0]), Double(components[1]), Double(components[2]))
    }

    private func lab(_ rgb: SIMD3<Double>) -> SIMD3<Double> {
        let linear = rgb.indices.map { channel in
            let value = rgb[channel] / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let r = linear[0], g = linear[1], b = linear[2]
        func axis(_ value: Double) -> Double {
            value > 216.0 / 24389 ? cbrt(value) : (24389.0 / 27 * value + 16) / 116
        }
        let x = axis((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047)
        let y = axis(0.2126729 * r + 0.7151522 * g + 0.0721750 * b)
        let z = axis((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883)
        return SIMD3(116 * y - 16, 500 * (x - y), 200 * (y - z))
    }
}
