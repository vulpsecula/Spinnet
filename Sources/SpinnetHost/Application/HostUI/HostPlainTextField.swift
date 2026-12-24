import AppKit

/// An editable field whose pill or well is drawn by the view around it. The
/// caret says it has the keyboard: macOS would ring the text's own rectangle
/// inside that shape.
class HostPlainTextField: NSTextField {
    override var focusRingType: NSFocusRingType { get { .none } set {} }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        cell?.focusRingType = .none
    }
}
