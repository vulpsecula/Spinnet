import CoreGraphics
import Foundation

/// Reads the `d` of an SVG path: every command there is.
enum SVGPath {
    static func path(_ text: String) -> CGPath? {
        let path = CGMutablePath()
        var reader = Reader(text)
        var command: Character = " "
        var point = CGPoint.zero, start = CGPoint.zero
        var control: CGPoint?, quadControl: CGPoint?
        while let next = reader.command(after: command) {
            command = next
            let isRelative = command.isLowercase
            let origin = isRelative ? point : .zero
            func pair() -> CGPoint? {
                guard let x = reader.number(), let y = reader.number() else { return nil }
                return CGPoint(x: origin.x + x, y: origin.y + y)
            }
            var curve: CGPoint?, quad: CGPoint?
            switch command.uppercased() {
            case "M":
                guard let end = pair() else { return nil }
                path.move(to: end)
                (point, start) = (end, end)
                command = isRelative ? "l" : "L"
            case "L":
                guard let end = pair() else { return nil }
                path.addLine(to: end)
                point = end
            case "H":
                guard let x = reader.number() else { return nil }
                point.x = origin.x + x
                path.addLine(to: point)
            case "V":
                guard let y = reader.number() else { return nil }
                point.y = origin.y + y
                path.addLine(to: point)
            case "C", "S":
                let mirrored = CGPoint(x: 2 * point.x - (control ?? point).x, y: 2 * point.y - (control ?? point).y)
                guard let first = command.uppercased() == "S" ? mirrored : pair(),
                      let second = pair(), let end = pair() else { return nil }
                path.addCurve(to: end, control1: first, control2: second)
                (point, curve) = (end, second)
            case "Q", "T":
                let mirrored = CGPoint(x: 2 * point.x - (quadControl ?? point).x, y: 2 * point.y - (quadControl ?? point).y)
                guard let first = command.uppercased() == "T" ? mirrored : pair(), let end = pair() else { return nil }
                path.addQuadCurve(to: end, control: first)
                (point, quad) = (end, first)
            case "A":
                guard let rx = reader.number(), let ry = reader.number(), let turn = reader.number(),
                      let isLarge = reader.flag(), let isClockwise = reader.flag(), let end = pair() else { return nil }
                addArc(to: path, from: point, to: end, radii: CGSize(width: rx, height: ry),
                       turn: turn * .pi / 180, isLarge: isLarge, isClockwise: isClockwise)
                point = end
            case "Z":
                path.closeSubpath()
                point = start
            default: return nil
            }
            (control, quadControl) = (curve, quad)
        }
        return reader.isAtEnd && !path.isEmpty ? path : nil
    }

    private static func addArc(to path: CGMutablePath, from start: CGPoint, to end: CGPoint, radii: CGSize,
                               turn: CGFloat, isLarge: Bool, isClockwise: Bool) {
        var rx = abs(radii.width), ry = abs(radii.height)
        guard start != end else { return }
        guard rx > 0, ry > 0 else { return path.addLine(to: end) }
        let dx = (start.x - end.x) / 2, dy = (start.y - end.y) / 2
        let x = cos(turn) * dx + sin(turn) * dy, y = cos(turn) * dy - sin(turn) * dx
        let excess = x * x / (rx * rx) + y * y / (ry * ry)
        if excess > 1 {
            rx *= excess.squareRoot()
            ry *= excess.squareRoot()
        }
        let reach = rx * rx * y * y + ry * ry * x * x
        let factor = max(0, (rx * rx * ry * ry - reach) / reach).squareRoot() * (isLarge == isClockwise ? -1 : 1)
        let cx = factor * rx * y / ry, cy = -factor * ry * x / rx
        let from = atan2((y - cy) / ry, (x - cx) / rx), to = atan2((-y - cy) / ry, (-x - cx) / rx)
        var sweep = to - from
        if isClockwise, sweep < 0 { sweep += 2 * .pi }
        if !isClockwise, sweep > 0 { sweep -= 2 * .pi }
        let toEllipse = CGAffineTransform(translationX: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
            .rotated(by: turn).translatedBy(x: cx, y: cy).scaledBy(x: rx, y: ry)
        path.addRelativeArc(center: .zero, radius: 1, startAngle: from, delta: sweep, transform: toEllipse)
    }

    private struct Reader {
        private let text: [Character]
        private var index = 0

        init(_ text: String) { self.text = Array(text) }

        var isAtEnd: Bool { index == text.count }

        private mutating func skipSeparators() {
            while index < text.count, text[index] == " " || text[index] == "," || text[index].isNewline { index += 1 }
        }

        mutating func command(after last: Character) -> Character? {
            skipSeparators()
            guard index < text.count else { return nil }
            guard text[index].isLetter else { return last }
            defer { index += 1 }
            return text[index]
        }

        mutating func flag() -> Bool? {
            skipSeparators()
            guard index < text.count, text[index] == "0" || text[index] == "1" else { return nil }
            defer { index += 1 }
            return text[index] == "1"
        }

        mutating func number() -> CGFloat? {
            skipSeparators()
            let start = index
            if index < text.count, text[index] == "-" || text[index] == "+" { index += 1 }
            var hasPoint = false
            while index < text.count, text[index].isNumber || (text[index] == "." && !hasPoint) {
                hasPoint = hasPoint || text[index] == "."
                index += 1
            }
            return Double(String(text[start..<index])).map { CGFloat($0) }
        }
    }
}
