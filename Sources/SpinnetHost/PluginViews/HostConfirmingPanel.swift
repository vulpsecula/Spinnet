import AppKit
import SpinnetWindowing
import SpinnetCore

/// A Host panel that shows a Host Confirmation over its own content, in the
/// same window as the operation it confirms: Plugin Views and Homebrew
/// Services. Requests queue; closing the panel declines the ones left.
class HostConfirmingPanel: HostPanel {
    private struct Confirmation {
        let id = UUID()
        let content: HostConfirmation
        let requester: HostConfirmationRequester?
        let answer: (HostConfirmationAnswer) -> Void
    }

    private let container = HostConfirmationContainer()
    private var confirmations: [Confirmation] = []
    private weak var contentResponder: NSResponder?

    /// Whether a confirmation covers the content.
    var showsConfirmation: Bool { container.overlay != nil }

    /// Puts `view` under any confirmation the panel shows.
    func setConfirmableContent(_ view: NSView) {
        container.frame = view.frame
        view.autoresizingMask = [.width, .height]
        container.subviews.filter { $0 !== container.overlay }.forEach { $0.removeFromSuperview() }
        container.addSubview(view, positioned: .below, relativeTo: container.overlay)
        contentView = container
    }

    /// What Escape does when no confirmation is shown.
    func cancelWithoutConfirmation() {}

    func presentConfirmation(_ confirmation: HostConfirmation, requester: HostConfirmationRequester? = nil,
                             answer: @escaping (HostConfirmationAnswer) -> Void) -> () -> Void {
        let request = Confirmation(content: confirmation, requester: requester, answer: answer)
        confirmations.append(request)
        if confirmations.count == 1 {
            // The window's field editor can be shared by different controls.
            // Save its owner so AppKit can restore the right editing session.
            if let editor = firstResponder as? NSTextView, editor.isFieldEditor {
                contentResponder = editor.delegate as? NSResponder
            } else {
                contentResponder = firstResponder
            }
            showConfirmation(request)
        }
        let id = request.id
        return { [weak self] in self?.finishConfirmation(id, answer: nil) }
    }

    private func showConfirmation(_ request: Confirmation) {
        let id = request.id
        let overlay = HostConfirmationOverlayView(confirmation: request.content, requester: request.requester) { [weak self] answer in
            self?.finishConfirmation(id, answer: answer)
        }
        overlay.setAccessibilityElement(true)
        overlay.setAccessibilityRole(.group)
        overlay.setAccessibilityLabel(request.content.localizedTitle)
        overlay.frame = container.bounds
        overlay.autoresizingMask = [.width, .height]
        container.setOverlay(overlay)
        overlay.layoutSubtreeIfNeeded()
        recalculateKeyViewLoop()
        if !makeFirstResponder(overlay) { _ = makeFirstResponder(nil) }
    }

    private func finishConfirmation(_ id: UUID, answer: HostConfirmationAnswer?) {
        guard let index = confirmations.firstIndex(where: { $0.id == id }) else { return }
        let request = confirmations.remove(at: index)
        if index == 0 {
            if let next = confirmations.first {
                showConfirmation(next)
            } else {
                container.setOverlay(nil)
                recalculateKeyViewLoop()
                if !makeFirstResponder(contentResponder) { _ = makeFirstResponder(nil) }
                contentResponder = nil
            }
        }
        if let answer { request.answer(answer) }
    }

    override func close() {
        let pending = confirmations
        confirmations.removeAll()
        container.setOverlay(nil)
        contentResponder = nil
        super.close()
        for request in pending { request.answer(.declined) }
    }

    override func orderOut(_ sender: Any?) {
        let pending = confirmations
        confirmations.removeAll()
        container.setOverlay(nil)
        contentResponder = nil
        super.orderOut(sender)
        for request in pending { request.answer(.declined) }
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if let overlay = container.overlay, let responder, responder !== self {
            guard let view = responder as? NSView, view.isDescendant(of: overlay) else { return false }
        }
        return super.makeFirstResponder(responder)
    }

    override func cancelOperation(_ sender: Any?) {
        if let request = confirmations.first {
            finishConfirmation(request.id, answer: .declined)
        } else {
            cancelWithoutConfirmation()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let overlay = container.overlay else { return super.performKeyEquivalent(with: event) }
        if handlesConfirmationKey(event) { return true }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        // The content's key equivalents are outside the active confirmation.
        return overlay.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if container.overlay != nil, event.type == .keyDown, handlesConfirmationKey(event) { return }
        super.sendEvent(event)
    }

    /// Escape always cancels. Return and keypad Enter press the filled
    /// button, and do nothing when the action cannot be undone.
    private func handlesConfirmationKey(_ event: NSEvent) -> Bool {
        switch event.charactersIgnoringModifiers {
        case "\u{1B}":
            if !event.isARepeat { cancelOperation(nil) }
            return true
        case "\r", "\u{03}":
            if !event.isARepeat, let overlay = container.overlay { overlay.hostDefaultButton?.performClick(nil) }
            return true
        default:
            return false
        }
    }

}

/// The Host overlay is a sibling above the content, with its own responder
/// subtree. Covering the content also removes it from hit testing and accessibility.
private final class HostConfirmationContainer: NSView {
    private(set) var overlay: NSView?

    func setOverlay(_ view: NSView?) {
        overlay?.removeFromSuperview()
        overlay = view
        if let view { addSubview(view, positioned: .above, relativeTo: nil) }
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let overlay else { return super.hitTest(point) }
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint) else { return nil }
        return overlay.hitTest(localPoint) ?? self
    }

    override func accessibilityChildren() -> [Any]? {
        guard let overlay else { return super.accessibilityChildren() }
        return [overlay]
    }
}

extension NSView {
    /// The enabled button Return presses in this view, if any.
    var hostDefaultButton: NSButton? {
        if let button = self as? NSButton, button.keyEquivalent == "\r", button.isEnabled { return button }
        for subview in subviews {
            if let button = subview.hostDefaultButton { return button }
        }
        return nil
    }
}
