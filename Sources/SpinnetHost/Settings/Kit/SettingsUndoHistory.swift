import AppKit

/// Changes already made in one sheet. ⌘Z takes the last one back and ⇧⌘Z
/// makes it again.
final class SettingsUndoHistory {
    private struct Step {
        /// Changes in a row with one tag, such as a drag through several
        /// places, are taken back together.
        let tag: String?
        let undo: () -> Void
        var redo: () -> Void
    }

    private var done: [Step] = []
    private var undone: [Step] = []
    private var isOpen = false

    var canUndo: Bool { !done.isEmpty }
    var canRedo: Bool { !undone.isEmpty }

    func record(tag: String? = nil, undo: @escaping () -> Void, redo: @escaping () -> Void) {
        undone = []
        if isOpen, let tag, let last = done.last, last.tag == tag {
            done[done.count - 1].redo = redo
        } else {
            done.append(Step(tag: tag, undo: undo, redo: redo))
        }
        isOpen = true
    }

    /// The next change starts a step of its own.
    func seal() { isOpen = false }

    func clear() {
        done = []
        undone = []
    }

    func undo() {
        guard let step = done.popLast() else { return }
        seal()
        step.undo()
        undone.append(step)
    }

    func redo() {
        guard let step = undone.popLast() else { return }
        seal()
        step.redo()
        done.append(step)
    }

    static func isUndo(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.charactersIgnoringModifiers?.lowercased() == "z"
            && event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command
    }

    /// Answers ⌘Z and ⇧⌘Z. A field that has typing of its own to take back
    /// goes first.
    func handle(_ event: NSEvent, in window: NSWindow?) -> Bool {
        guard event.type == .keyDown, event.charactersIgnoringModifiers?.lowercased() == "z" else { return false }
        let editor = window?.firstResponder as? NSTextView
        switch event.modifierFlags.intersection([.command, .option, .control, .shift]) {
        case .command where canUndo && editor?.undoManager?.canUndo != true: undo()
        case [.command, .shift] where canRedo && editor?.undoManager?.canRedo != true: redo()
        default: return false
        }
        return true
    }
}
