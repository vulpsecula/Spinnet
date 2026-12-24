import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

/// A Plugin View's multiline field is one field of a form: Tab and
/// Shift-Tab move to the next and previous field instead of typing a tab,
/// and Escape closes the view as it does from any other field.
final class FocusMovingTextEditorTests: XCTestCase {
    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    func testTabAndShiftTabMoveFocusAndEscapeReachesTheWindow() {
        let coordinator = FocusMovingTextEditor.TextDelegate(onChange: { _ in })
        let window = RecordingWindow()
        let textView = NSTextView()
        window.contentView = NSView()
        window.contentView?.addSubview(textView)
        textView.string = "Note"

        XCTAssertTrue(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertTab(_:))))
        XCTAssertTrue(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertBacktab(_:))))
        XCTAssertTrue(coordinator.textView(textView, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        XCTAssertEqual(window.moves, ["next", "previous"])
        XCTAssertEqual(window.cancels, 1)
        XCTAssertEqual(textView.string, "Note", "Tab types nothing")

        XCTAssertFalse(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertNewline(_:))),
                       "Return still starts a new line")
        XCTAssertFalse(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertTabIgnoringFieldEditor(_:))),
                       "Option-Tab still types a tab")
    }

    /// The placeholder is drawn by the text view itself, where its text
    /// starts, so the two line up whatever the insets.
    func testThePlaceholderStartsWhereTheTextDoes() throws {
        let scrollView = FocusMovingTextEditor.makeScrollView(text: "", placeholder: "Anything else", delegate: nil)
        let textView = try XCTUnwrap(scrollView.documentView as? FocusMovingTextEditor.PlaceholderTextView)
        XCTAssertEqual(textView.placeholder, "Anything else")
        XCTAssertEqual(textView.accessibilityPlaceholderValue(), "Anything else")
        let padding = try XCTUnwrap(textView.textContainer).lineFragmentPadding
        XCTAssertEqual(textView.placeholderOrigin,
                       NSPoint(x: textView.textContainerOrigin.x + padding, y: textView.textContainerOrigin.y))
    }

    /// In a form that submits on Return, Return submits and Shift-Return or
    /// Option-Return starts a new line.
    func testReturnSubmitsWhenTheFormSaysSo() {
        var submits = 0
        var modifiers: NSEvent.ModifierFlags = []
        let coordinator = FocusMovingTextEditor.TextDelegate(onChange: { _ in },
                                                          onReturn: { submits += 1 }, modifiers: { modifiers })
        let textView = NSTextView()

        XCTAssertTrue(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(submits, 1)
        modifiers = .shift
        XCTAssertFalse(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertNewline(_:))),
                       "Shift-Return starts a new line")
        modifiers = []
        XCTAssertFalse(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))),
                       "Option-Return starts a new line")
        XCTAssertEqual(submits, 1)
    }

    /// The field is as tall as its text, from one line up to a limit, and
    /// scrolls beyond it, so a long text shows in full where it fits.
    func testTheFieldGrowsWithItsText() {
        let width: CGFloat = 400
        let one = FocusMovingTextEditor.idealHeight(of: "Hello", width: width)
        let three = FocusMovingTextEditor.idealHeight(of: "One\nTwo\nThree", width: width)
        let many = FocusMovingTextEditor.idealHeight(of: String(repeating: "Line\n", count: 100), width: width)
        XCTAssertGreaterThan(three, one * 2)
        XCTAssertEqual(many, FocusMovingTextEditor.maximumHeight)
        XCTAssertEqual(FocusMovingTextEditor.idealHeight(of: "", width: width), one, "An empty field is one line tall")
        XCTAssertGreaterThan(FocusMovingTextEditor.idealHeight(of: "One\n", width: width), one,
                             "A new line at the end shows at once")
    }

    /// Text starts at the top of the field, however tall the field is.
    func testTheTextStartsAtTheTopOfTheField() throws {
        let scrollView = FocusMovingTextEditor.makeScrollView(text: "Hi", placeholder: "", delegate: nil)
        scrollView.frame = NSRect(x: 0, y: 0, width: 400, height: 200)
        scrollView.layoutSubtreeIfNeeded()
        let textView = try XCTUnwrap(scrollView.documentView)
        XCTAssertEqual(textView.frame.maxY, scrollView.contentView.bounds.maxY, accuracy: 0.5,
                       "The text view fills the field, so its first line is at the top")
    }

    func testReturnLeavesMarkedTextToTheInputMethod() {
        let delegate = FocusMovingTextEditor.TextDelegate(onChange: { _ in }, onReturn: { XCTFail("Unexpected submit") })
        let textView = ComposingTextView()
        XCTAssertFalse(delegate.textView(textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
    }

    func testTypingReportsTheNewText() {
        var text = ""
        let coordinator = FocusMovingTextEditor.TextDelegate(onChange: { text = $0 })
        let textView = NSTextView()
        textView.string = "Hello"
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        XCTAssertEqual(text, "Hello")
    }
}

private final class RecordingWindow: HostWindow {
    var moves: [String] = []
    var cancels = 0

    override func selectNextKeyView(_ sender: Any?) { moves.append("next") }
    override func selectPreviousKeyView(_ sender: Any?) { moves.append("previous") }
    override func cancelOperation(_ sender: Any?) { cancels += 1 }
}

private final class ComposingTextView: NSTextView {
    override func hasMarkedText() -> Bool { true }
}
