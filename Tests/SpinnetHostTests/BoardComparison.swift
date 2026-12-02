import AppKit
import XCTest

/// The offscreen board comparator, also used for individual SwiftUI/AppKit twins.
struct BoardPixelDifference {
    let changedRatio: Double
    let largestRegion: CGFloat

    var passes: Bool { changedRatio <= 0.005 && largestRegion <= 24 }

    init(_ baseline: NSBitmapImageRep, _ candidate: NSBitmapImageRep) throws {
        let width = baseline.pixelsWide
        let height = baseline.pixelsHigh
        let scale = CGFloat(width) / baseline.size.width
        guard width == candidate.pixelsWide, height == candidate.pixelsHigh,
              baseline.size == candidate.size, width > 0, height > 0 else {
            throw ComparisonError.differentBitmapSizes
        }

        let left = try Self.rgb(baseline)
        let right = try Self.rgb(candidate)
        let cellSize = max(1, Int((4 * scale).rounded()))
        let columns = (width + cellSize - 1) / cellSize
        let rows = (height + cellSize - 1) / cellSize
        var strong = [Int](repeating: 0, count: columns * rows)
        var changed = 0

        // Blurring the signed difference is equivalent to subtracting the
        // two 3×3 box blurs. Keep the sum to avoid rounding the thresholds.
        for y in 0..<height {
            for x in 0..<width {
                var red = 0, green = 0, blue = 0
                for dy in -1...1 {
                    let row = min(height - 1, max(0, y + dy)) * width
                    for dx in -1...1 {
                        let index = (row + min(width - 1, max(0, x + dx))) * 4
                        red += Int(left[index]) - Int(right[index])
                        green += Int(left[index + 1]) - Int(right[index + 1])
                        blue += Int(left[index + 2]) - Int(right[index + 2])
                    }
                }
                let difference = max(abs(red), abs(green), abs(blue))
                if difference > 24 * 9 { changed += 1 }
                if difference > 64 * 9 { strong[(y / cellSize) * columns + x / cellSize] += 1 }
            }
        }
        changedRatio = Double(changed) / Double(width * height)
        largestRegion = CGFloat(Self.largestRegion(
            strong.map { $0 * 10 > cellSize * cellSize }, columns: columns, rows: rows
        ) * cellSize) / scale
    }

    private enum ComparisonError: Error { case differentBitmapSizes }

    private static func rgb(_ rep: NSBitmapImageRep) throws -> [UInt8] {
        let image = try XCTUnwrap(rep.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                                                   bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Int(pixels[index + 3])
            if alpha > 0 && alpha < 255 {
                for channel in index..<(index + 3) {
                    pixels[channel] = UInt8(min(255, (Int(pixels[channel]) * 255 + alpha / 2) / alpha))
                }
            }
        }
        return pixels
    }

    private static func largestRegion(_ strong: [Bool], columns: Int, rows: Int) -> Int {
        var remaining = strong
        var largest = 0
        for index in strong.indices where remaining[index] {
            remaining[index] = false
            var stack = [index]
            var left = index % columns, right = left
            var top = index / columns, bottom = top
            while let cell = stack.popLast() {
                let x = cell % columns
                let y = cell / columns
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where (0..<columns).contains(nx) && (0..<rows).contains(ny) {
                    let neighbor = ny * columns + nx
                    if remaining[neighbor] {
                        remaining[neighbor] = false
                        stack.append(neighbor)
                    }
                }
            }
            largest = max(largest, right - left + 1, bottom - top + 1)
        }
        return largest
    }
}

/// The same key and nearest-frame matching as the frozen boards. SwiftUI
/// reports a selectable Text twice, as AXStaticText and as an AXUnknown with
/// only the same value and frame; AppKit's selectable label is the
/// AXStaticText alone, so such an AXUnknown twin is dropped first.
enum BoardAccessibilityDifference {
    private static let frame = try! NSRegularExpression(pattern: #" @(-?[\d.]+),(-?[\d.]+),(-?[\d.]+),(-?[\d.]+)$"#)
    private static let field = try! NSRegularExpression(pattern: #" (label|title|value|help)="((?:[^"\\]|\\.)*)""#)
    private static let clock = try! NSRegularExpression(
        pattern: #"\b\d{1,2} \w+ \d{4}(?:,? at \d{1,2}:\d{2}(?:\s?[ap]m)?)?|\b\d{1,2}:\d{2}(?:\s?[ap]m)?"#,
        options: .caseInsensitive
    )
    private static let containers = ["AXGroup", "AXScrollArea", "AXList", "AXOutline", "AXTable", "AXSplitGroup"]

    static func compare(_ baseline: String, _ candidate: String) -> [String] {
        let left = Dictionary(grouping: parse(baseline), by: \.key)
        let right = Dictionary(grouping: parse(candidate), by: \.key)
        var differences: [String] = []
        for key in Set(left.keys).union(right.keys).sorted() {
            var available = right[key] ?? []
            for entry in left[key] ?? [] {
                guard let nearest = available.indices.min(by: {
                    distance(entry.frame, available[$0].frame) < distance(entry.frame, available[$1].frame)
                }) else {
                    differences.append("Missing \(key)")
                    continue
                }
                let paired = available.remove(at: nearest)
                if distance(entry.frame, paired.frame) > 1, !containers.contains(where: key.hasPrefix) {
                    differences.append("Moved \(key) \(entry.frame) → \(paired.frame)")
                }
            }
            differences.append(contentsOf: available.map { "Extra \($0.key)" })
        }
        return differences
    }

    private struct Entry {
        let key: String
        let frame: [Double]
    }

    private static func parse(_ dump: String) -> [Entry] {
        let raw: [(body: String, frame: [Double])] = dump.split(whereSeparator: \.isNewline).compactMap { line in
            let body = String(line)
            let scan = NSRange(body.startIndex..., in: body)
            if let match = frame.firstMatch(in: body, range: scan), let range = Range(match.range, in: body) {
                let positions = (1...4).compactMap { Range(match.range(at: $0), in: body).flatMap { Double(body[$0]) } }
                return (String(body[..<range.lowerBound]), positions)
            }
            guard !body.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return (body, [])
        }
        func twin(_ body: String, frame: [Double]) -> (role: String, key: String)? {
            onlyValue(body).map { ($0.role, "\($0.value)\u{0}\(frame)") }
        }
        let statics = Set(raw.compactMap { twin($0.body, frame: $0.frame) }.filter { $0.role == "AXStaticText" }.map(\.key))
        return raw.compactMap { entry in
            if let twin = twin(entry.body, frame: entry.frame), twin.role == "AXUnknown", statics.contains(twin.key) {
                return nil
            }
            return Entry(key: normalized(entry.body), frame: entry.frame)
        }
    }

    /// The role and value of an element that carries nothing but a value.
    private static func onlyValue(_ body: String) -> (role: String, value: String)? {
        let parts = body.split(separator: " ", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        let rest = " " + parts[1]
        let scan = NSRange(rest.startIndex..., in: rest)
        let matches = field.matches(in: rest, range: scan)
        guard matches.count == 1, let name = Range(matches[0].range(at: 1), in: rest), rest[name] == "value",
              let value = Range(matches[0].range(at: 2), in: rest),
              field.stringByReplacingMatches(in: rest, range: scan, withTemplate: "")
                .trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return (String(parts[0]), String(rest[value]))
    }

    private static func normalized(_ body: String) -> String {
        let normalized = clock.stringByReplacingMatches(in: body, range: NSRange(body.startIndex..., in: body), withTemplate: "<time>")
        let parts = normalized.split(separator: " ", maxSplits: 1)
        let role = parts[0].split(separator: "/", maxSplits: 1)
        var key = role[0] == "AXMenuButton" ? "AXPopUpButton" : String(role[0])
        if role.count == 2 { key += role[1] == "AXToggle" ? "/AXSwitch" : "/" + role[1] }
        guard parts.count == 2 else { return key }

        let rest = " " + parts[1]
        let scan = NSRange(rest.startIndex..., in: rest)
        var fields: [String: String] = [:]
        for match in field.matches(in: rest, range: scan) {
            if let name = Range(match.range(at: 1), in: rest), let value = Range(match.range(at: 2), in: rest) {
                fields[String(rest[name])] = String(rest[value])
            }
        }
        var names: [String] = []
        for field in ["label", "title"] {
            if let name = fields[field], !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        if !names.isEmpty { key += " name=\"\(names.joined(separator: " | "))\"" }
        for field in ["value", "help"] {
            if let value = fields[field], !value.isEmpty { key += " \(field)=\"\(value)\"" }
        }
        let tail = field.stringByReplacingMatches(in: rest, range: scan, withTemplate: "")
            .trimmingCharacters(in: .whitespaces)
        return tail.isEmpty ? key : key + " " + tail
    }

    private static func distance(_ left: [Double], _ right: [Double]) -> Double {
        guard left.count == right.count else { return .infinity }
        return zip(left, right).map { abs($0 - $1) }.max() ?? 0
    }
}
