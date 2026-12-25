import AppKit
import CoreText
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

/// Wrapped text left one word on its last line ("…which displays the /
/// translation.") and split Chinese words over two lines (允/许, 设/置)
/// (typography review, 2026-12-25).
final class HostLineBreaksTests: XCTestCase {
    private func lines(_ text: String, width: CGFloat, size: CGFloat = 13, limit: Int? = nil,
                       settles: Bool = true) -> [String] {
        let attributed = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size)])
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        return HostLineBreaks.lines(of: text as NSString, typesetter: typesetter, width: width, limit: limit, settles: settles)
            .map { (text as NSString).substring(with: $0).trimmingCharacters(in: .whitespaces) }
    }

    private func width(of text: String, size: CGFloat = 13) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width)
    }

    func testTheLastLineIsNotALoneWord() {
        let text = "Sends the configured text to Bob, which displays the translation."
        let room = width(of: "Sends the configured text to Bob, which displays the") + 4
        XCTAssertEqual(lines(text, width: room, settles: false).last, "translation.")
        XCTAssertEqual(lines(text, width: room), ["Sends the configured text to Bob, which displays", "the translation."])
        let short = "The Menu closes, and the Action works on the App you are in."
        XCTAssertEqual(lines(short, width: width(of: "The Menu closes, and the Action works on the App you") + 4).last, "you are in.")
    }

    func testEachParagraphIsSettledByItself() {
        let text = "Sends the configured text to Bob, which displays the translation.\nDone"
        let room = width(of: "Sends the configured text to Bob, which displays the") + 4
        XCTAssertEqual(lines(text, width: room).map { $0.trimmingCharacters(in: .newlines) },
                       ["Sends the configured text to Bob, which displays", "the translation.", "Done"])
    }

    func testChineseWordsStayWhole() {
        for (text, filled, whole) in [("插件仅在你允许时才能查看。", "插件仅在你允", "插件仅在你"),
                                      ("本指南会带你完成设置，再由你亲自用一次。", "本指南会带你完成设", "本指南会带你完成"),
                                      ("关闭窗口后未保存的更改可能会丢失。", "关闭窗口后未", "关闭窗口后"),
                                      ("拷贝的内容保留 1 周后清除。", "拷贝的内容保留 1", "拷贝的内容保留"),
                                      ("可以重新从“通用”打开本指南。", "可以重新从“通", "可以重新从")] {
            let room = width(of: filled) + 3
            XCTAssertEqual(lines(text, width: room, settles: false).first, filled, "this width does not split a word")
            XCTAssertEqual(lines(text, width: room).first, whole)
        }
    }

    func testABreakIsNeverBoughtWithALineOrHiddenText() {
        let texts = ["购买激活码可以支持它的开发，并且不再显示此提醒。拷贝的文本、图像和文件会在此 Mac 上保留 1 周。",
                     "Every feature keeps working. If Spinnet is useful to you, an Activation Code supports its development."]
        for text in texts {
            for room in stride(from: CGFloat(40), through: 420, by: 7) {
                let filled = lines(text, width: room, settles: false), settled = lines(text, width: room)
                XCTAssertLessThanOrEqual(settled.count, filled.count, "\(room)")
                XCTAssertEqual(settled.joined().filter { $0 != " " }, text.filter { $0 != " " })
                for line in settled where line.count > 1 { XCTAssertLessThanOrEqual(width(of: line), room + 1, line) }
                XCTAssertEqual(lines(text, width: room, limit: 2).count, min(2, filled.count))
            }
        }
    }

    /// A label is given the size it asked for: the narrower frame must not
    /// break the text again.
    @MainActor
    func testALabelKeepsItsHeightAtTheSizeItAskedFor() {
        for text in ["购买激活码可以支持它的开发，并且不再显示此提醒。", "Sends the configured text to Bob, which displays the translation."] {
            let label = HostLabel(text)
            for room in stride(from: CGFloat(60), through: 420, by: 9) {
                let size = label.size(forWidth: room)
                XCTAssertEqual(label.size(forWidth: size.width).height, size.height, "\(room)")
            }
        }
    }

    /// Selecting lays the text out again in the window's field editor.
    @MainActor
    func testSelectingTextKeepsItsLines() throws {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        for (text, room): (String, CGFloat) in [
            ("Spinnet 会按照该 App 自身的“退出”菜单项关闭它。未保存的更改可能会丢失。", width(of: "Spinnet 会按照该 App 自身的“退出”菜单项关闭它。未保") + 3),
            ("Sends the configured text to Bob, which displays the translation.", width(of: "Sends the configured text to Bob, which displays the") + 4)
        ] {
            let label = HostLabel(text)
            label.isSelectable = true
            label.frame = NSRect(x: 0, y: 0, width: room, height: label.size(forWidth: room).height)
            content.addSubview(label)
            label.layoutSubtreeIfNeeded()
            let field = try XCTUnwrap(label.subviews.first as? NSTextField)
            field.selectText(nil)
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            var starts: [Int] = []
            if let manager = editor.textLayoutManager {
                manager.ensureLayout(for: manager.documentRange)
                manager.enumerateTextLayoutFragments(from: nil) { fragment in
                    let base = manager.offset(from: manager.documentRange.location, to: fragment.rangeInElement.location)
                    starts += fragment.textLineFragments.map { base + $0.characterRange.location }
                    return true
                }
            } else {
                let manager = try XCTUnwrap(editor.layoutManager), container = try XCTUnwrap(editor.textContainer)
                manager.ensureLayout(for: container)
                manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { _, _, _, glyphs, _ in
                    starts.append(manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil).location)
                }
            }
            let drawn = lines(text, width: room)
            XCTAssertEqual(starts.count, drawn.count)
            XCTAssertEqual(starts.last.map { (text as NSString).substring(from: $0) }, drawn.last)
            window.makeFirstResponder(nil)
            label.removeFromSuperview()
        }
    }

    func testAMenuTitleKeepsAPrefixWithItsWord() {
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        XCTAssertEqual(MenuTitleLayoutEngine.lines(of: "拷贝所选文本", maxWidth: 56, font: font), ["拷贝", "所选文本"])
    }
}
