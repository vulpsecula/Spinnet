import CoreGraphics
import Foundation
import simd

/// What the Hub draws for one icon: the cap's fill and the subject on top.
struct HubCap {
    /// The cap's fill. Points use the icon's unit-square coordinates, origin top-left, y down.
    enum Fill: Equatable {
        case solid(CGColor)
        case linear(stops: [(location: CGFloat, color: CGColor)], start: CGPoint, end: CGPoint)

        static func == (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case let (.solid(lhs), .solid(rhs)):
                return lhs == rhs
            case let (.linear(lhsStops, lhsStart, lhsEnd), .linear(rhsStops, rhsStart, rhsEnd)):
                return lhsStart == rhsStart && lhsEnd == rhsEnd && lhsStops.elementsEqual(rhsStops) {
                    $0.location == $1.location && $0.color == $1.color
                }
            default:
                return false
            }
        }
    }

    let fill: Fill
    /// Extracted foreground in the source icon's coordinates; for a fallback
    /// that fills the cap, a crop of its body; or the whole body, cut out of
    /// its rim, for one that shows the icon itself.
    let subject: CGImage
    /// The subject's opaque bounds (alpha > 0.1) in the unit square, origin top-left, y down.
    let subjectBounds: CGRect
    /// True when the foreground could not be separated from the icon's background.
    let isFallback: Bool
    /// Whether the drawing should scale the subject to the cap's diameter.
    let fillsCap: Bool
    /// Whether the subject is a rounded icon's whole body, which cannot be
    /// split from its background, such as Finder's face: it is drawn whole
    /// inside the cap, on the Hub's neutral fill, so nothing of it is cut.
    let isWholeBody: Bool

    /// How much of the cap's diameter a whole body spans: a squircle's
    /// corners reach 0.61 of its side from the centre, so at 0.75 they stay
    /// inside the circle.
    static let wholeBodyScale: CGFloat = 0.75

    init(fill: Fill, subject: CGImage, subjectBounds: CGRect, isFallback: Bool, fillsCap: Bool = false,
         isWholeBody: Bool = false) {
        self.fill = fill
        self.subject = subject
        self.subjectBounds = subjectBounds
        self.isFallback = isFallback
        self.fillsCap = fillsCap
        self.isWholeBody = isWholeBody
    }
}

enum HubCapExtractor {
    /// Pure and thread-safe; may be called from any queue.
    static func cap(for icon: CGImage) -> HubCap {
        let size = HubAnalysis.size
        guard let bitmap = HubBitmap(icon, width: size, height: size) else {
            return HubCap(fill: .solid(hubColor(.zero)), subject: icon, subjectBounds: .zero, isFallback: true)
        }

        let analysis = HubAnalysis(bitmap)
        if analysis.isRoundedSquare {
            // A large foreground can dominate the usual band. A narrower band can recover
            // a neutral plate or confirm the wider fit, but can also miss half a split body.
            var wideModel: HubBackground?
            for nearRim in [false, true] {
                let samples = analysis.bandSamples(from: bitmap, nearRim: nearRim)
                guard let model = HubBackground.fit(to: samples) else { continue }
                if nearRim {
                    guard model.isNeutral || wideModel?.isConsistent(with: model) == true else { continue }
                } else {
                    wideModel = model
                }
                guard let mask = analysis.subjectMask(in: bitmap, model: model, samples: samples, nearRim: nearRim),
                      let output = HubBitmap(icon, width: icon.width, height: icon.height, mask: mask) else { continue }
                if model.isPaleNeutral { output.clearPaleFringe(near: model.center) }
                guard let subject = output.context.makeImage() else { continue }
                return HubCap(fill: model.fill(in: analysis), subject: subject,
                              subjectBounds: output.alphaBounds(threshold: 25), isFallback: false)
            }
        }

        if analysis.isRoundedSquare, analysis.bodyCrop(in: icon) != nil, let whole = analysis.bodyRect(in: icon),
           let mask = analysis.bodyMask(),
           let output = HubBitmap(icon, width: icon.width, height: icon.height, mask: mask),
           let subject = output.context.makeImage()?.cropping(to: whole) {
            // A rounded icon shows whole: cropping into its body cut faces.
            return HubCap(fill: .solid(hubColor(analysis.medianBodyColor(in: bitmap))), subject: subject,
                          subjectBounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                          isFallback: true, fillsCap: true, isWholeBody: true)
        }
        if let crop = analysis.bodyCrop(in: icon), let mask = analysis.bodyMask() {
            let color = hubColor(analysis.medianBodyColor(in: bitmap))
            if let output = HubBitmap(icon, width: icon.width, height: icon.height, mask: mask, fill: color),
               let subject = output.context.makeImage()?.cropping(to: crop) {
                return HubCap(fill: .solid(color), subject: subject,
                              subjectBounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                              isFallback: true, fillsCap: true)
            }
        }

        let samples = analysis.bandSamples(from: bitmap)
        let original = icon.width == size && icon.height == size
            ? bitmap : HubBitmap(icon, width: icon.width, height: icon.height) ?? bitmap
        return HubCap(fill: .solid(hubColor(analysis.medianEdgeColor(samples: samples, bitmap: bitmap))),
                      subject: icon, subjectBounds: original.alphaBounds(threshold: 25), isFallback: true)
    }

    /// Spinnet's own subject and the CSS 161° fill from its App icon.
    static func spinnet() -> HubCap? {
        let name = "HubSpinnetSubject" // Not localized: PNG resource name
        let url = Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.module.url(forResource: name, withExtension: "png")
        guard let url, let provider = CGDataProvider(url: url as CFURL),
              let image = CGImage(pngDataProviderSource: provider, decode: nil, shouldInterpolate: true,
                                  intent: .defaultIntent),
              let bitmap = HubBitmap(image, width: image.width, height: image.height),
              let subject = bitmap.context.makeImage() else { return nil }

        let angle = 161 * CGFloat.pi / 180
        let dx = sin(angle), dy = -cos(angle)
        // CSS places the endpoints on the projections of the extreme corners.
        let halfLength = (abs(dx) + abs(dy)) / 2
        let start = CGPoint(x: 0.5 - dx * halfLength, y: 0.5 - dy * halfLength)
        let end = CGPoint(x: 0.5 + dx * halfLength, y: 0.5 + dy * halfLength)
        let stops: [(CGFloat, CGColor)] = [
            (0, hubColor(SIMD3(0xDA, 0xE9, 0xFD))),
            (0.5, hubColor(SIMD3(0xA6, 0xCA, 0xFD))),
            (1, hubColor(SIMD3(0x7F, 0xB4, 0xFD)))
        ]
        return HubCap(fill: .linear(stops: stops, start: start, end: end), subject: subject,
                      subjectBounds: bitmap.alphaBounds(threshold: 25), isFallback: false)
    }
}

/// Caches caps per bundle identifier (LRU, capacity 16), thread-safe.
final class HubCapCache {
    private let capacity: Int
    private let lock = NSLock()
    private var caps: [String: HubCap] = [:]
    private var recency: [String] = []
    private var generation = 0

    init(capacity: Int = 16) {
        self.capacity = max(0, capacity)
    }

    func cap(forBundleIdentifier id: String, icon: () -> CGImage?) -> HubCap? {
        lock.lock()
        if let cached = cachedCap(for: id) {
            lock.unlock()
            return cached
        }
        let currentGeneration = generation
        lock.unlock()

        let extracted = icon().map { HubCapExtractor.cap(for: $0) }
        lock.lock()
        defer { lock.unlock() }
        // An extraction started before a clear must not repopulate the cache.
        guard generation == currentGeneration else { return extracted }
        if let cached = cachedCap(for: id) { return cached }
        guard let extracted, capacity > 0 else { return extracted }
        if recency.count == capacity {
            caps.removeValue(forKey: recency.removeFirst())
        }
        caps[id] = extracted
        recency.append(id)
        return extracted
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        caps.removeAll()
        recency.removeAll()
        generation &+= 1
    }

    private func cachedCap(for id: String) -> HubCap? {
        guard let cap = caps[id], let index = recency.firstIndex(of: id) else { return nil }
        recency.remove(at: index)
        recency.append(id)
        return cap
    }
}

private let hubColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

private func clampedRGB(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
    simd_clamp(rgb, .zero, SIMD3(repeating: 255))
}

private func hubColor(_ rgb: SIMD3<Float>) -> CGColor {
    let clamped = clampedRGB(rgb) / 255
    return CGColor(colorSpace: hubColorSpace,
                   components: [CGFloat(clamped.x), CGFloat(clamped.y), CGFloat(clamped.z), 1])!
}

private struct HubBitmap {
    let context: CGContext
    var pixels: UnsafeBufferPointer<UInt8> {
        UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                            count: context.bytesPerRow * context.height)
    }

    init?(_ image: CGImage, width: Int, height: Int, mask: CGImage? = nil, fill: CGColor? = nil) {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: hubColorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                          | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.interpolationQuality = .medium
        if let fill {
            context.setFillColor(fill)
            context.fill(rect)
        }
        if let mask { context.clip(to: rect, mask: mask) }
        context.draw(image, in: rect)
        self.context = context
    }

    func alphaBounds(threshold: UInt8) -> CGRect {
        var bounds = HubPixelBounds()
        let pixels = pixels
        for y in 0..<context.height {
            let row = y * context.bytesPerRow
            for x in 0..<context.width where pixels[row + x * 4 + 3] > threshold {
                bounds.include(x: x, y: y)
            }
        }
        let rect = bounds.rect
        let width = CGFloat(context.width), height = CGFloat(context.height)
        return CGRect(x: rect.minX / width, y: rect.minY / height,
                      width: rect.width / width, height: rect.height / height)
    }

    func clearPaleFringe(near background: SIMD3<Float>) {
        // Upsampling the mask can give pale body pixels a little alpha just outside
        // a high-contrast edge. Check those pixels at the source resolution.
        let data = context.data!.assumingMemoryBound(to: UInt8.self)
        for offset in Swift.stride(from: 0, to: context.bytesPerRow * context.height, by: 4) {
            let alpha = data[offset + 3]
            guard alpha > 0, alpha < 255 else { continue }
            let opacity = Float(alpha) / 255
            let rgb = SIMD3(Float(data[offset]), Float(data[offset + 1]), Float(data[offset + 2]))
            let tolerance = 60 * opacity + 1.75 // Allow for rounding the three premultiplied channels.
            if simd_length_squared(rgb - background * opacity) <= tolerance * tolerance {
                data[offset] = 0
                data[offset + 1] = 0
                data[offset + 2] = 0
                data[offset + 3] = 0
            }
        }
    }
}

private struct HubPixelBounds {
    private var left = Int.max, top = Int.max, right = -1, bottom = -1

    mutating func include(x: Int, y: Int) {
        left = min(left, x)
        right = max(right, x)
        top = min(top, y)
        bottom = max(bottom, y)
    }

    var rect: CGRect {
        guard right >= left else { return .zero }
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }
}

private struct HubBandSample {
    let x: Float
    let y: Float
    let rgb: SIMD3<Float>
}

private struct HubAnalysis {
    static let size = 256
    private static let stride = size + 2
    private static let cellCount = stride * stride
    // Clear 3% of the source at the body edge, plus two analysis pixels for resampling.
    private static let rimDepth = UInt16(ceil(0.03 * Double(size * 3))) + 6
    private static let bandStart = UInt16(ceil(0.06 * Double(size * 3)))
    private static let bandEnd = UInt16(floor(0.12 * Double(size * 3)))
    private static let cross = [-stride, -1, 1, stride]
    private static let surrounding = cross + [-stride - 1, -stride + 1, stride - 1, stride + 1]

    private let depth: [UInt16]
    private let bodyCount: Int
    private let bodyBounds: CGRect

    init(_ bitmap: HubBitmap) {
        let size = Self.size, stride = Self.stride
        let pixels = bitmap.pixels
        var depth = [UInt16](repeating: 0, count: Self.cellCount)
        var bodyBounds = HubPixelBounds()
        var bodyCount = 0
        for y in 0..<size {
            for x in 0..<size where pixels[(y * size + x) * 4 + 3] > 127 {
                depth[(y + 1) * stride + x + 1] = UInt16(size * 3)
                bodyBounds.include(x: x, y: y)
                bodyCount += 1
            }
        }

        // A zero-padded 3–4 chamfer transform also measures edges that touch the image boundary.
        for y in 0..<size {
            for x in 0..<size {
                let i = (y + 1) * stride + x + 1
                let axial = min(depth[i - 1], depth[i - stride]) + 3
                let diagonal = min(depth[i - stride - 1], depth[i - stride + 1]) + 4
                depth[i] = min(depth[i], axial, diagonal)
            }
        }
        for y in (0..<size).reversed() {
            for x in (0..<size).reversed() {
                let i = (y + 1) * stride + x + 1
                let axial = min(depth[i + 1], depth[i + stride]) + 3
                let diagonal = min(depth[i + stride - 1], depth[i + stride + 1]) + 4
                depth[i] = min(depth[i], axial, diagonal)
            }
        }

        self.depth = depth
        self.bodyBounds = bodyBounds.rect
        self.bodyCount = bodyCount
    }

    var isRoundedSquare: Bool {
        bodyCount * 100 <= Self.size * Self.size * 97 && hasBody
    }

    private var hasBody: Bool {
        let extent = bodyBounds.width * bodyBounds.height
        return CGFloat(bodyCount) > 0.82 * extent
            && min(bodyBounds.width, bodyBounds.height) >= 0.9 * max(bodyBounds.width, bodyBounds.height)
            && depth[(Self.size / 2 + 1) * Self.stride + Self.size / 2 + 1] > Self.bandEnd
    }

    func bodyCrop(in icon: CGImage) -> CGRect? {
        guard hasBody else { return nil }
        let x = Int(bodyBounds.midX), y = Int(bodyBounds.midY)
        let centerDepth = depth[(y + 1) * Self.stride + x + 1]
        // The 3–4 chamfer distance is at most sqrt(10) times the Euclidean
        // distance. Leave room for the rim cut and high-quality interpolation.
        let radius = floor((Double(centerDepth) - Double(Self.rimDepth)) / sqrt(10)) - 2
        guard radius > 0 else { return nil }
        let scaleX = CGFloat(icon.width) / CGFloat(Self.size)
        let scaleY = CGFloat(icon.height) / CGFloat(Self.size)
        return CGRect(x: (CGFloat(x) + 0.5 - radius) * scaleX,
                      y: (CGFloat(y) + 0.5 - radius) * scaleY,
                      width: 2 * radius * scaleX, height: 2 * radius * scaleY)
    }

    /// The whole body's bounds in the icon's pixels, made square about its
    /// centre.
    func bodyRect(in icon: CGImage) -> CGRect? {
        guard hasBody else { return nil }
        let scaleX = CGFloat(icon.width) / CGFloat(Self.size)
        let scaleY = CGFloat(icon.height) / CGFloat(Self.size)
        let side = max(bodyBounds.width * scaleX, bodyBounds.height * scaleY)
        return CGRect(x: bodyBounds.midX * scaleX - side / 2, y: bodyBounds.midY * scaleY - side / 2,
                      width: side, height: side).integral
    }

    func bodyMask() -> CGImage? {
        var alpha = [UInt8](repeating: 0, count: Self.size * Self.size)
        for y in 0..<Self.size {
            for x in 0..<Self.size where depth[(y + 1) * Self.stride + x + 1] > Self.rimDepth {
                alpha[y * Self.size + x] = 255
            }
        }
        return Self.maskImage(alpha)
    }

    private func color(at offset: Int, in pixels: UnsafeBufferPointer<UInt8>) -> SIMD3<Float> {
        let scale = 255 / Float(pixels[offset + 3])
        return SIMD3(Float(pixels[offset]), Float(pixels[offset + 1]), Float(pixels[offset + 2])) * scale
    }

    private static func samplingBand(nearRim: Bool) -> ClosedRange<UInt16> {
        nearRim ? (rimDepth + 1)...bandStart : bandStart...bandEnd
    }

    func bandSamples(from bitmap: HubBitmap, nearRim: Bool = false) -> [HubBandSample] {
        let pixels = bitmap.pixels
        let size = Self.size, stride = Self.stride
        let band = Self.samplingBand(nearRim: nearRim)
        var samples: [HubBandSample] = []
        for y in Swift.stride(from: 0, to: size, by: 2) {
            for x in Swift.stride(from: 0, to: size, by: 2) {
                let distance = depth[(y + 1) * stride + x + 1]
                guard band.contains(distance) else { continue }
                samples.append(HubBandSample(x: Self.coordinate(x), y: Self.coordinate(y),
                                             rgb: color(at: (y * size + x) * 4, in: pixels)))
            }
        }
        return samples
    }

    func medianBodyColor(in bitmap: HubBitmap) -> SIMD3<Float> {
        var red = HubHistogram(), green = HubHistogram(), blue = HubHistogram()
        let pixels = bitmap.pixels
        for y in Swift.stride(from: 0, to: Self.size, by: 2) {
            for x in Swift.stride(from: 0, to: Self.size, by: 2)
                where depth[(y + 1) * Self.stride + x + 1] > Self.rimDepth {
                let rgb = color(at: (y * Self.size + x) * 4, in: pixels)
                red.add(rgb.x)
                green.add(rgb.y)
                blue.add(rgb.z)
            }
        }
        return SIMD3(red.percentile(0.5), green.percentile(0.5), blue.percentile(0.5))
    }

    func medianEdgeColor(samples: [HubBandSample], bitmap: HubBitmap) -> SIMD3<Float> {
        var red = HubHistogram(), green = HubHistogram(), blue = HubHistogram()
        if samples.isEmpty {
            let pixels = bitmap.pixels
            let size = Self.size, stride = Self.stride
            for y in 0..<size {
                for x in 0..<size {
                    let distance = depth[(y + 1) * stride + x + 1]
                    guard distance > 0, distance < Self.bandStart else { continue }
                    let rgb = color(at: (y * size + x) * 4, in: pixels)
                    red.add(rgb.x)
                    green.add(rgb.y)
                    blue.add(rgb.z)
                }
            }
        } else {
            for sample in samples {
                red.add(sample.rgb.x)
                green.add(sample.rgb.y)
                blue.add(sample.rgb.z)
            }
        }
        return SIMD3(red.percentile(0.5), green.percentile(0.5), blue.percentile(0.5))
    }

    func subjectMask(in bitmap: HubBitmap, model: HubBackground, samples: [HubBandSample], nearRim: Bool) -> CGImage? {
        let residuals = model.residuals(in: samples)
        let median = residuals.percentile(0.5)
        // A fit to the narrower band needs stronger agreement because it sees less of the body.
        guard median < (nearRim ? 10 : 18), residuals.percentile(0.75) < 36 else { return nil }
        // Limit the influence of foreground that crosses the sampling band.
        // Pale neutral bodies can carry a much stronger cast shadow than their color variation.
        let midpoint = max(model.isPaleNeutral ? 75 : 6,
                           min(40, max(median + 5 * residuals.spread(around: median),
                                       1.35 * residuals.percentile(0.95))))
        let low = 0.8 * midpoint, high = 1.2 * midpoint
        let size = Self.size, stride = Self.stride, cellCount = Self.cellCount
        let band = Self.samplingBand(nearRim: nearRim)
        let pixels = bitmap.pixels
        var labels = [UInt8](repeating: 0, count: cellCount)
        var alpha = [UInt8](repeating: 0, count: cellCount)
        var queue: [Int] = []
        var interiorCount = 0
        queue.reserveCapacity(bodyCount)

        for y in 0..<size {
            let rowColor = model.center + model.dy * Self.coordinate(y)
            for x in 0..<size {
                let i = (y + 1) * stride + x + 1
                let distance = depth[i]
                guard distance > Self.rimDepth else { continue }
                interiorCount += 1
                let expected = rowColor + model.dx * Self.coordinate(x)
                let residual = simd_length(color(at: (y * size + x) * 4, in: pixels) - clampedRGB(expected))
                if residual < high {
                    let t = max(0, (residual - low) / (high - low))
                    alpha[i] = UInt8((255 * t * t * (3 - 2 * t)).rounded())
                    if band.contains(distance) {
                        labels[i] = 2
                        queue.append(i)
                    } else {
                        labels[i] = 1
                    }
                } else {
                    alpha[i] = 255
                }
            }
        }

        // Only pixels reached from the band can fade into the background.
        Self.flood(&queue, labels: &labels, from: 1, to: 2, neighbors: Self.cross)
        for i in 0..<cellCount where depth[i] > Self.rimDepth {
            if labels[i] != 2 { alpha[i] = 255 }
            labels[i] = alpha[i] > 127 ? 1 : 0
        }

        var subjectCount = 0
        for i in 0..<cellCount where labels[i] == 1 {
            queue.removeAll(keepingCapacity: true)
            queue.append(i)
            labels[i] = 2
            Self.flood(&queue, labels: &labels, from: 1, to: 2, neighbors: Self.surrounding)
            guard queue.contains(where: { depth[$0] > Self.bandEnd }) else { continue }
            subjectCount += queue.count
            for cell in queue { labels[cell] = 3 }
        }
        guard subjectCount * 100 <= interiorCount * 92 else { return nil }

        var bounds = HubPixelBounds()
        var mask = [UInt8](repeating: 0, count: size * size)
        for y in 0..<size {
            for x in 0..<size {
                let i = (y + 1) * stride + x + 1
                if labels[i] == 3 {
                    bounds.include(x: x, y: y)
                    mask[y * size + x] = alpha[i]
                } else if alpha[i] > 0, alpha[i] <= 127,
                          Self.surrounding.contains(where: { labels[i + $0] == 3 }) {
                    mask[y * size + x] = alpha[i]
                }
            }
        }

        // Thin glyphs can have little opaque coverage while occupying a substantial footprint.
        guard bounds.rect.width * bounds.rect.height >= 0.04 * CGFloat(bodyCount) else { return nil }
        return Self.maskImage(mask)
    }

    private static func maskImage(_ alpha: [UInt8]) -> CGImage? {
        let size = Self.size
        guard let provider = CGDataProvider(data: Data(alpha) as CFData) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: size,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func flood(_ queue: inout [Int], labels: inout [UInt8],
                              from source: UInt8, to destination: UInt8, neighbors: [Int]) {
        var cursor = 0
        while cursor < queue.count {
            let cell = queue[cursor]
            cursor += 1
            for offset in neighbors {
                let next = cell + offset
                if labels[next] == source {
                    labels[next] = destination
                    queue.append(next)
                }
            }
        }
    }

    private static func coordinate(_ pixel: Int) -> Float {
        (Float(pixel) + 0.5) / Float(size) - 0.5
    }

    func edge(from center: SIMD2<Float>, along direction: SIMD2<Float>) -> SIMD2<Float> {
        let step = 1 / Float(Self.size)
        func isInside(at distance: Float) -> Bool {
            let position = (center + direction * distance) * Float(Self.size)
            return position.x >= 0 && position.y >= 0
                && position.x < Float(Self.size) && position.y < Float(Self.size)
                && depth[(Int(position.y) + 1) * Self.stride + Int(position.x) + 1] > 0
        }

        var inner: Float = 0, outer = step
        while isInside(at: outer) {
            inner = outer
            outer += step
        }
        for _ in 0..<8 {
            let middle = (inner + outer) / 2
            if isInside(at: middle) { inner = middle } else { outer = middle }
        }
        return center + direction * ((inner + outer) / 2)
    }

    var center: SIMD2<Float> {
        SIMD2(Float(bodyBounds.midX) / Float(Self.size), Float(bodyBounds.midY) / Float(Self.size))
    }
}

private struct HubHistogram {
    private var bins = [Int](repeating: 0, count: 444)
    private var count = 0

    mutating func add(_ value: Float) {
        bins[Int(value.rounded())] += 1
        count += 1
    }

    func percentile(_ fraction: Float) -> Float {
        guard count > 0 else { return 0 }
        let rank = Int(Float(count - 1) * fraction)
        var total = 0
        for (index, frequency) in bins.enumerated() {
            total += frequency
            if total > rank { return Float(index) }
        }
        return 0
    }

    func spread(around median: Float) -> Float {
        let center = Int(median)
        var total = bins[center]
        for offset in 0..<bins.count {
            if total > count / 2 { return 1.4826 * Float(offset) }
            if center - offset - 1 >= 0 { total += bins[center - offset - 1] }
            if center + offset + 1 < bins.count { total += bins[center + offset + 1] }
        }
        return 0
    }
}

private struct HubBackground {
    let center: SIMD3<Float>
    let dx: SIMD3<Float>
    let dy: SIMD3<Float>

    var isNeutral: Bool { center.max() - center.min() < 16 }
    var isPaleNeutral: Bool { isNeutral && center.min() > 220 }

    func isConsistent(with other: Self) -> Bool {
        simd_distance(center, other.center) < 35
            && simd_distance(dx, other.dx) < 60
            && simd_distance(dy, other.dy) < 60
    }

    static func fit(to samples: [HubBandSample]) -> Self? {
        guard var model = leastSquares(samples, around: nil, cutoff: 0) else { return nil }
        for _ in 0..<5 {
            let residuals = model.residuals(in: samples)
            let median = residuals.percentile(0.5)
            let cutoff = max(4, median + 4 * residuals.spread(around: median))
            guard let updated = leastSquares(samples, around: model, cutoff: cutoff) else { return nil }
            model = updated
        }
        return model
    }

    private static func leastSquares(_ samples: [HubBandSample], around model: Self?, cutoff: Float) -> Self? {
        var total: Float = 0
        var x: Float = 0, y: Float = 0, xx: Float = 0, xy: Float = 0, yy: Float = 0
        var rgb = SIMD3<Float>.zero, xRGB = rgb, yRGB = rgb
        for sample in samples {
            let weight: Float
            if let model {
                let error = sample.rgb - clampedRGB(model.color(atX: sample.x, y: sample.y))
                let inlier = max(0, 1 - simd_length_squared(error) / (cutoff * cutoff))
                weight = inlier * inlier
            } else {
                weight = 1
            }
            let wx = weight * sample.x, wy = weight * sample.y
            total += weight
            x += wx
            y += wy
            xx += wx * sample.x
            xy += wx * sample.y
            yy += wy * sample.y
            rgb += weight * sample.rgb
            xRGB += wx * sample.rgb
            yRGB += wy * sample.rgb
        }
        guard total >= 3 else { return nil }
        let mean = rgb / total
        let varX = xx - x * x / total
        let varY = yy - y * y / total
        let covXY = xy - x * y / total
        let determinant = varX * varY - covXY * covXY
        guard determinant > 0.0001 else { return nil }

        let covX = xRGB - x * mean, covY = yRGB - y * mean
        let dx = (varY * covX - covXY * covY) / determinant
        let dy = (varX * covY - covXY * covX) / determinant
        return Self(center: mean - (x * dx + y * dy) / total, dx: dx, dy: dy)
    }

    func residuals(in samples: [HubBandSample]) -> HubHistogram {
        var histogram = HubHistogram()
        for sample in samples {
            let expected = color(atX: sample.x, y: sample.y)
            let error = sample.rgb - clampedRGB(expected)
            histogram.add(simd_length(error))
        }
        return histogram
    }

    private func color(atX x: Float, y: Float) -> SIMD3<Float> {
        center + dx * x + dy * y
    }

    func fill(in analysis: HubAnalysis) -> HubCap.Fill {
        // The principal direction preserves the most spatial color variation across all channels.
        let angle = 0.5 * atan2(2 * simd_dot(dx, dy), simd_length_squared(dx) - simd_length_squared(dy))
        let direction = SIMD2(cos(angle), sin(angle))
        let start = analysis.edge(from: analysis.center, along: -direction)
        let end = analysis.edge(from: analysis.center, along: direction)
        let first = color(atX: start.x - 0.5, y: start.y - 0.5)
        let last = color(atX: end.x - 0.5, y: end.y - 0.5)
        guard simd_distance(first, last) >= 4 else { return .solid(hubColor(center)) }
        return .linear(stops: [(0, hubColor(first)), (1, hubColor(last))],
                       start: CGPoint(x: CGFloat(start.x), y: CGFloat(start.y)),
                       end: CGPoint(x: CGFloat(end.x), y: CGFloat(end.y)))
    }
}
