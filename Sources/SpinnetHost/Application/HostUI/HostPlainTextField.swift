import AppKit

class HostPlainTextField: NSTextField {
    override var focusRingType: NSFocusRingType { get { .none } set {} }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        cell?.focusRingType = .none
    }
}
