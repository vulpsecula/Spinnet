import AppKit

enum FocusMovingTextEditor {
    static let font = NSFont.preferredFont(forTextStyle: .body)
    static let inset = NSSize(width: 0, height: 4)
    static let maximumHeight: CGFloat = 240

    class PlaceholderTextView: NSTextView {
        var placeholder = "" {
            didSet {
                setAccessibilityPlaceholderValue(placeholder)
                needsDisplay = true
            }
        }

        var onFocusChange: ((Bool) -> Void)?

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            onFocusChange?(true)
            return true
        }

        override func resignFirstResponder() -> Bool {
            guard super.resignFirstResponder() else { return false }
            onFocusChange?(false)
            return true
        }

        var placeholderOrigin: NSPoint {
            NSPoint(x: textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0), y: textContainerOrigin.y)
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard string.isEmpty, !hasMarkedText(), !placeholder.isEmpty else { return }
            (placeholder as NSString).draw(at: placeholderOrigin, withAttributes: [
                .font: font ?? .preferredFont(forTextStyle: .body),
                .foregroundColor: NSColor.placeholderTextColor
            ])
        }
    }

    static func makeScrollView(text: String, placeholder: String, delegate: NSTextViewDelegate?,
                               textView: PlaceholderTextView = PlaceholderTextView()) -> NSScrollView {
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.delegate = delegate
        textView.font = font
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = inset
        textView.string = text
        textView.placeholder = placeholder
        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        return scrollView
    }

    static func idealHeight(of text: String, width: CGFloat, maximum: CGFloat = maximumHeight) -> CGFloat {
        let padding = NSTextContainer().lineFragmentPadding
        let measured = (text.isEmpty || text.hasSuffix("\n") ? text + " " : text) as NSString
        let bounds = measured.boundingRect(with: NSSize(width: max(width - 2 * padding, 1), height: .greatestFiniteMagnitude),
                                           options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return min(ceil(bounds.height) + 2 * inset.height, maximum)
    }

    final class TextDelegate: NSObject, NSTextViewDelegate {
        private let onChange: (String) -> Void
        var onReturn: (() -> Void)?
        private let modifiers: () -> NSEvent.ModifierFlags

        init(onChange: @escaping (String) -> Void, onReturn: (() -> Void)? = nil,
             modifiers: @escaping () -> NSEvent.ModifierFlags = { NSApp.currentEvent?.modifierFlags ?? [] }) {
            self.onChange = onChange
            self.onReturn = onReturn
            self.modifiers = modifiers
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            onChange(textView.string)
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertTab(_:)):
                textView.window?.selectNextKeyView(nil)
            case #selector(NSResponder.insertBacktab(_:)):
                textView.window?.selectPreviousKeyView(nil)
            case #selector(NSResponder.cancelOperation(_:)):
                textView.window?.cancelOperation(nil)
            case #selector(NSResponder.insertNewline(_:)) where onReturn != nil && !modifiers().contains(.shift):
                guard !textView.hasMarkedText() else { return false }
                onReturn?()
            default:
                return false
            }
            return true
        }
    }
}
