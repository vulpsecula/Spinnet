import AppKit

final class ConfigurationTextEditorView: HostView, PluginSheetMeasuring, NSTextViewDelegate {
    let textView: NSTextView
    private let scroll: NSScrollView
    private let border = CAShapeLayer()
    private let placeholder: HostLabel?
    private let focusMoving: Bool
    private let minimumHeight: CGFloat = 84
    var formLayout = false
    private let onChange: (String) -> Void
    private var focusDelegate: FocusMovingTextView.Coordinator?

    init(text: String, placeholder: String, tabMovesFocus: Bool = false,
         onReturn: (() -> Void)? = nil, onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        focusMoving = tabMovesFocus
        if tabMovesFocus {
            let editor = FocusMovingTextView.PlaceholderTextView()
            textView = editor
            scroll = FocusMovingTextView.makeScrollView(text: text, placeholder: placeholder, delegate: nil, textView: editor)
            self.placeholder = nil
        } else {
            scroll = NSTextView.scrollableTextView()
            guard let editor = scroll.documentView as? NSTextView else {
                preconditionFailure("The text scroll view must contain a text view") // Not localized: an internal invariant
            }
            textView = editor
            self.placeholder = HostLabel(placeholder, color: .secondaryLabelColor)
            editor.isRichText = false
            editor.importsGraphics = false
            editor.allowsUndo = true
            editor.font = .systemFont(ofSize: 13)
            editor.string = text
            editor.drawsBackground = false
            scroll.drawsBackground = false
        }
        super.init()
        border.lineWidth = 1
        border.fillColor = nil
        layer?.addSublayer(border)
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        addSubview(scroll)
        if let placeholder = self.placeholder {
            // Hit testing always stays with the editor, including its hint.
            placeholder.accessibilityKind = .text
            addSubview(placeholder, positioned: .below, relativeTo: scroll)
            placeholder.isHidden = !text.isEmpty
        }
        if focusMoving {
            let delegate = FocusMovingTextView.Coordinator(text: .init(get: { [weak self] in self?.textView.string ?? "" },
                                                                      set: { [weak self] in self?.textChanged($0) }),
                                                          onReturn: onReturn)
            focusDelegate = delegate
            textView.delegate = delegate
        } else {
            textView.delegate = self
        }
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        border.strokeColor = NSColor.separatorColor.cgColor
    }

    func updateText(_ text: String) {
        guard textView.string != text, !textView.hasMarkedText() else { return }
        let length = (text as NSString).length
        let selection = textView.selectedRange()
        textView.string = text
        if selection.location <= length, selection.length <= length - selection.location {
            textView.setSelectedRange(selection)
        }
        updateLayout()
    }

    func textDidChange(_ notification: Notification) { textChanged(textView.string) }

    func size(forWidth width: CGFloat) -> NSSize {
        let width = width.isFinite ? width : 200
        let height = focusMoving ? FocusMovingTextView.idealHeight(of: textView.string, width: max(1, width - 8))
            : minimumHeight + (formLayout ? formHeightAllowance : 0)
        return NSSize(width: width, height: height + 8)
    }

    /// The form's baseline row gives the editor an extra line of breathing
    /// room around the first line of its placeholder.
    var formHeightAllowance: CGFloat {
        let font = HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
        return PluginSheetTypography.textLayout.defaultBaselineOffset(for: font) - 4
    }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat { formLayout ? 4 : 0 }

    override var intrinsicContentSize: NSSize {
        size(forWidth: bounds.width > 0 ? bounds.width : 200)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.width != newSize.width
        super.setFrameSize(newSize)
        if changed && focusMoving { invalidateIntrinsicContentSize() }
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds.insetBy(dx: 4, dy: 4)
        withoutLayerActions {
            border.frame = bounds.insetBy(dx: -1, dy: -1)
            border.path = StageGlassView.outline(in: border.bounds.insetBy(dx: 1, dy: 1), radius: 6)
        }
        if let placeholder {
            let size = placeholder.size(forWidth: max(1, bounds.width - 20))
            placeholder.frame = NSRect(origin: NSPoint(x: 10, y: 12), size: size)
        }
    }

    private func textChanged(_ text: String) {
        updateLayout()
        onChange(text)
    }

    private func updateLayout() {
        placeholder?.isHidden = !textView.string.isEmpty
        invalidateIntrinsicContentSize()
        var item: NSView? = self
        while let view = item {
            view.needsLayout = true
            item = view.superview
        }
    }
}
