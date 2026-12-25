import AppKit
import CoreText

/// Where the Host's wrapped text breaks. Core Text fills each line as far as
/// it goes; this keeps Chinese words and a number with its measure word
/// whole, and gives a last line of a word or two some company, without ever
/// adding a line.
struct HostLineBreaks {
    /// Text longer than this is content, such as a copied page, and is only
    /// filled.
    private static let longestSettled = 2_000

    private let text: NSString
    private let typesetter: CTTypesetter
    private let width: CGFloat
    private let words: HostWordStarts

    /// The lines `text` takes at `width`, at most `limit` of them; the last
    /// one ends before the text does where the limit cuts it.
    static func lines(of text: NSString, typesetter: CTTypesetter, width: CGFloat, limit: Int?,
                      settles: Bool = true) -> [NSRange] {
        let breaks = HostLineBreaks(text: text, typesetter: typesetter, width: width, words: HostWordStarts(text))
        let filled = breaks.fill(limit: limit, keepsWords: false)
        guard settles, width.isFinite, filled.count > 1, text.length <= longestSettled else { return filled }
        let whole = breaks.fill(limit: limit, keepsWords: true)
        let isCut = filled.last.map(NSMaxRange) != text.length
        // Keeping words whole must not cost a line or hide more text.
        var lines = isCut || whole.last.map(NSMaxRange) == text.length ? whole : filled
        if !isCut {
            if lines.count > filled.count { lines = filled }
            breaks.settleLastLines(&lines)
        }
        return lines
    }

    private func fill(limit: Int?, keepsWords: Bool) -> [NSRange] {
        var lines: [NSRange] = []
        var start = 0
        while start < text.length, lines.count < limit ?? .max {
            let suggested = CTTypesetterSuggestLineBreak(typesetter, start, width.isFinite ? width : .greatestFiniteMagnitude)
            var end = start + (suggested > 0 ? suggested : text.rangeOfComposedCharacterSequence(at: start).length)
            if keepsWords, end < text.length, !isNewline(end - 1) {
                let word = words.start(at: end)
                if word > start, end - word <= HostWordStarts.longestMove { end = word }
            }
            lines.append(NSRange(location: start, length: end - start))
            start = end
        }
        return lines
    }

    /// A paragraph's last line shorter than this share of the width takes
    /// words from the line above; a single word does so sooner.
    private static let shortLastLine: CGFloat = 0.15
    private static let shortLastWord: CGFloat = 1 / 3
    /// The line above keeps at least this share.
    private static let shortestDonor: CGFloat = 0.5

    private func settleLastLines(_ lines: inout [NSRange]) {
        for index in lines.indices.dropFirst()
        where NSMaxRange(lines[index]) == text.length || isNewline(NSMaxRange(lines[index]) - 1) {
            guard !isNewline(lines[index].location - 1) else { continue }
            while true {
                let share = words.last(in: lines[index]) == nil ? Self.shortLastWord : Self.shortLastLine
                guard measure(lines[index]) < width * share else { break }
                let above = lines[index - 1]
                guard let start = words.last(in: above) else { break }
                let donor = NSRange(location: above.location, length: start - above.location)
                let last = NSRange(location: start, length: NSMaxRange(lines[index]) - start)
                guard measure(donor) >= width * Self.shortestDonor, measure(last) <= width else { break }
                lines[index - 1] = donor
                lines[index] = last
            }
        }
    }

    private func measure(_ range: NSRange) -> CGFloat {
        let line = CTTypesetterCreateLine(typesetter, CFRange(location: range.location, length: range.length))
        return CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
    }

    private func isNewline(_ index: Int) -> Bool {
        UnicodeScalar(text.character(at: index)).map(CharacterSet.newlines.contains) ?? false
    }
}

/// Where a line may start in text that mixes words set apart by spaces with
/// Chinese, which has none.
final class HostWordStarts {
    /// Farther than this a word is not kept whole.
    static let longestMove = 6
    /// Single characters that belong to the word after them (所选, 未保存).
    private static let prefixes: Set<Character> = ["所", "未", "不", "本", "此", "第", "每", "各", "该"]
    private static let openers: Set<Character> = ["“", "‘", "（", "《", "「", "『", "【", "〈", "(", "["]
    private static let closers: Set<Character> = ["”", "’", "）", "》", "」", "』", "】", "〉", ")", "]",
                                                  "，", "。", "、", "；", "：", "？", "！", ",", ".", ";", ":", "?", "!", "…"]

    private let text: NSString
    private lazy var tokenizer = CFStringTokenizerCreate(nil, text, CFRange(location: 0, length: text.length),
                                                         kCFStringTokenizerUnitWord, nil)

    init(_ text: NSString) { self.text = text }

    /// The start of the word a break at `index` would split, or `index`
    /// where it splits none.
    func start(at index: Int) -> Int {
        guard index > 0, index < text.length, isHan(index) else { return index }
        var start = index
        if isHan(start - 1), let word = word(at: start) { start = word.location }
        while start > 0, Self.prefixes.contains(character(start - 1)),
              let prefix = word(at: start - 1), prefix.length == 1 { start -= 1 }
        // A number stays with its measure word (1 周, 3 个).
        var number = start
        if number > 1, character(number - 1) == " " { number -= 1 }
        let digitsEnd = number
        while number > 0, character(number - 1).isASCII, character(number - 1).isNumber { number -= 1 }
        if number < digitsEnd, number == 0 || isHan(number - 1)
            || (character(number - 1) == " " && number > 1 && isHan(number - 2)) { start = number }
        while start > 0, Self.openers.contains(character(start - 1)) { start -= 1 }
        return start
    }

    /// The last place inside `line` where another line could start.
    func last(in line: NSRange) -> Int? {
        var index = NSMaxRange(line) - 1
        while index > line.location {
            if starts(at: index) { return index }
            index -= 1
        }
        return nil
    }

    private func starts(at index: Int) -> Bool {
        let before = character(index - 1), here = character(index)
        guard here != " ", !Self.closers.contains(here) else { return false }
        if before == " " { return start(at: index) == index }
        guard isHan(index) || Self.openers.contains(here) else { return false }
        return (isHan(index - 1) || "，。、；：？！".contains(before)) && start(at: index) == index
    }

    private func word(at index: Int) -> NSRange? {
        guard let tokenizer, CFStringTokenizerGoToTokenAtIndex(tokenizer, index) != [] else { return nil }
        let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
        return NSRange(location: range.location, length: range.length)
    }

    private func isHan(_ index: Int) -> Bool { character(index).isHan }

    private func character(_ index: Int) -> Character {
        UnicodeScalar(text.character(at: index)).map(Character.init) ?? "\u{FFFC}"
    }
}

extension Character {
    /// A Chinese character, not its punctuation.
    var isHan: Bool { unicodeScalars.first.map { $0.properties.isIdeographic } ?? false }
}
