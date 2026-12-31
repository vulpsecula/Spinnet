import AppKit
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

@MainActor final class SettingsSearchFieldTests: XCTestCase {
    /// Two copies of the prompt, the label's and the field editor's, once lay
    /// a point apart whenever an empty field had the focus.
    func testThePromptIsDrawnOnceInEveryState() throws {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let row = SettingsSearchRow(prompt: "Search icons")
            row.onClear = {}
            row.frame = NSRect(x: 0, y: 0, width: 240, height: 28)
            let window = HostWindow(contentRect: row.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: name)
            window.contentView = row
            defer { window.close() }
            row.layoutSubtreeIfNeeded()
            XCTAssertTrue(window.makeFirstResponder(nil))
            let empty = try ink(of: row)
            XCTAssertGreaterThan(empty, 50)

            XCTAssertTrue(window.makeFirstResponder(row.field))
            let editor = try XCTUnwrap(row.field.currentEditor() as? NSTextView)
            editor.insertionPointColor = .clear
            XCTAssertEqual(try ink(of: row), empty, accuracy: empty * 0.02, "Focused and empty")

            editor.setMarkedText("sou", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            editor.didChangeText()
            XCTAssertTrue(try label(of: row).isHidden, "An input method composes over no prompt")
            editor.unmarkText()
            editor.string = ""
            editor.didChangeText()
            XCTAssertEqual(try ink(of: row), empty, accuracy: empty * 0.02, "Emptied again")

            editor.insertText("star", replacementRange: NSRange(location: 0, length: 0))
            XCTAssertTrue(try label(of: row).isHidden)
            row.field.stringValue = ""
            XCTAssertEqual(try ink(of: row), empty, accuracy: empty * 0.02, "Cleared")
            XCTAssertTrue(window.makeFirstResponder(nil))
            XCTAssertEqual(try ink(of: row), empty, accuracy: empty * 0.02, "Without the focus")
            XCTAssertEqual(row.field.accessibilityPlaceholderValue(), "Search icons")
        }
    }

    private func label(of row: SettingsSearchRow) throws -> HostLabel {
        try XCTUnwrap(row.field.subviews.compactMap { $0 as? HostLabel }.first)
    }

    private func ink(of row: SettingsSearchRow) throws -> Double {
        row.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(row.bitmapImageRepForCachingDisplay(in: row.field.frame))
        row.cacheDisplay(in: row.field.frame, to: bitmap)
        return (0..<bitmap.pixelsHigh).reduce(0) { sum, y in
            (0..<bitmap.pixelsWide).reduce(sum) { $0 + Double(bitmap.colorAt(x: $1, y: y)?.alphaComponent ?? 0) }
        }
    }
}
