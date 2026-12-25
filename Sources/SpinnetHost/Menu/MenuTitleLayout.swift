import AppKit

/// A Slot's title as the Menu draws it: one line, or two when one is too
/// short for it.
struct MenuTitleLayout {
    let lines: [String]
    let font: NSFont
    let lineHeight: CGFloat

    var height: CGFloat { lineHeight * CGFloat(lines.count) }
}

/// Breaks a Slot's title between words into at most two lines of like
/// length. A line that is still too wide ends in an ellipsis when drawn; a
/// word is never broken.
enum MenuTitleLayoutEngine {
    static func lines(of title: String, maxWidth: CGFloat, font: NSFont) -> [String] {
        let title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard width(of: title, font: font) > maxWidth else { return [title] }
        var best: (lines: [String], score: CGFloat)?
        for lines in twoLineBreaks(of: title) {
            let widths = lines.map { width(of: $0, font: font) }
            let cut = widths.reduce(0) { $0 + max(0, $1 - maxWidth) }
            let score = cut * 1_000 + abs(widths[0] - widths[1])
            if score < best?.score ?? .infinity { best = (lines, score) }
        }
        return best?.lines ?? [title]
    }

    /// Every way to set `title` in at most two lines with the lines' widths:
    /// whole first, then in two lines, those of like length before others.
    static func candidates(for title: String, font: NSFont) -> [(lines: [String], widths: [CGFloat])] {
        let title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        func measured(_ lines: [String]) -> (lines: [String], widths: [CGFloat]) {
            (lines, lines.map { width(of: $0, font: font) })
        }
        return [measured([title])] + twoLineBreaks(of: title).map(measured).sorted {
            abs($0.widths[0] - $0.widths[1]) < abs($1.widths[0] - $1.widths[1])
        }
    }

    private static func twoLineBreaks(of title: String) -> [[String]] {
        breaks(in: title).map { [String(title[..<$0]).trimmingCharacters(in: .whitespaces), String(title[$0...])] }
    }

    /// Where a second line may start: at a word after a space, and between
    /// two words of a script written without spaces.
    private static func breaks(in title: String) -> [String.Index] {
        var starts: [String.Index] = []
        let words = HostWordStarts(title as NSString)
        title.enumerateSubstrings(in: title.startIndex..., options: [.byWords, .substringNotRequired]) { _, word, _, _ in
            guard word.lowerBound > title.startIndex else { return }
            let before = title[title.index(before: word.lowerBound)]
            let offset = title.utf16.distance(from: title.startIndex, to: word.lowerBound)
            if words.start(at: offset) == offset,
               before == " " || (before.isWrittenWithoutSpaces && title[word.lowerBound].isWrittenWithoutSpaces) {
                starts.append(word.lowerBound)
            }
        }
        return starts
    }

    private static func width(of text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }
}

private extension Character {
    /// Han and kana.
    var isWrittenWithoutSpaces: Bool {
        unicodeScalars.first.map { $0.properties.isIdeographic || (0x3040...0x30FF).contains($0.value) } ?? false
    }
}
