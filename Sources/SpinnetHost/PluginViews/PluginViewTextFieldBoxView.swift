import AppKit
import QuartzCore
import SpinnetCore

/// One-line text field inside `PluginFieldBoxView`, with an optional status
/// line below it that focuses the field on click and animates accent changes.
final class PluginViewTextFieldBoxView: PageLayoutView, NSTextFieldDelegate {
    let textField: PluginViewPlainTextField
    let box = PluginFieldBoxView()
    private let status = HostLabel(style: HostTextStyle(size: 12, weight: .medium), color: .secondaryLabelColor)
    private let onChange: (String) -> Void
    private let onSubmit: () -> Void
    private var currentAccent: PluginViewAccent?
    private var isFirstResponder = false

    /// Allows twin tests to draw the focused ring offscreen.
    var overrideFocused: Bool? { didSet { updateFocusState() } }

    init(text: String, onChange: @escaping (String) -> Void, onSubmit: @escaping () -> Void) {
        self.onChange = onChange
        self.onSubmit = onSubmit
        textField = PluginViewPlainTextField(text: text)
        super.init()
        textField.delegate = self
        textField.onFocusChange = { [weak self] focused in
            self?.isFirstResponder = focused
            self?.updateFocusState()
        }
        status.lineLimit = 1
        status.truncationMode = .middle
        status.accessibilityKind = .hidden
        status.isHidden = true
        for view in [box, textField, status] as [NSView] { addSubview(view) }
        setAccessibilityChildren([textField])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(title: String, placeholder: String, text: String, status: String?, accent: PluginViewAccent?) {
        textField.placeholderString = placeholder
        textField.spokenTitle = title
        textField.spokenHelp = (status?.isEmpty == false) ? status : nil
        // Never overwrite while editing or composing with an input method.
        if textField.currentEditor() == nil, textField.stringValue != text {
            textField.stringValue = text
        }
        self.status.text = status ?? ""
        self.status.isHidden = status == nil
        let color = accent?.statusColor ?? .secondaryLabelColor
        if currentAccent != accent {
            if window != nil, !self.status.isHidden {
                let transition = CATransition()
                transition.type = .fade
                transition.duration = 0.18
                transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                self.status.layer?.add(transition, forKey: "accentColor")
            }
            currentAccent = accent
        }
        self.status.textColor = color
        box.accent = accent
        updateFocusState()
        invalidatePageLayout()
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let inner = max(1, width - 20)
        let fieldHeight = textField.intrinsicContentSize.height
        let statusHeight = status.isHidden ? 0 : 1 + status.size(forWidth: inner).height
        return NSSize(width: width, height: 2 * PluginUIStyle.fieldVerticalInset + fieldHeight + statusHeight)
    }

    override func layout() {
        super.layout()
        updateFocusState()
        let inner = max(1, bounds.width - 20)
        let fieldHeight = textField.intrinsicContentSize.height
        box.frame = bounds
        // Plain NSTextField draws its cell 2 points inside its frame.
        place(textField, x: 10 - 2, y: PluginUIStyle.fieldVerticalInset, size: NSSize(width: inner + 4, height: fieldHeight))
        if !status.isHidden {
            place(status, x: 10, y: PluginUIStyle.fieldVerticalInset + 1 + fieldHeight, size: NSSize(width: inner, height: status.size(forWidth: inner).height))
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if !status.isHidden, status.frame.contains(local) { return self }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !status.isHidden, status.frame.contains(point) {
            focusTextField()
            return
        }
        super.mouseDown(with: event)
    }

    private func focusTextField() {
        _ = window?.makeFirstResponder(textField)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window {
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didUpdateNotification] {
                NotificationCenter.default.removeObserver(self, name: name, object: window)
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didUpdateNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowKeyStateChanged),
                                                       name: name, object: window)
            }
            DispatchQueue.main.async { [weak self] in self?.updateFocusState() }
        }
        updateFocusState()
    }

    @objc private func windowKeyStateChanged() { updateFocusState() }

    private func updateFocusState() {
        box.focused = overrideFocused ?? (isFirstResponder && (window?.isKeyWindow == true || window?.isVisible == false))
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) {
        if let editor = textField.currentEditor() as? NSTextView, editor.hasMarkedText() { return }
        onChange(textField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            onSubmit()
            return true
        case #selector(NSResponder.insertTab(_:)):
            textField.window?.selectKeyView(following: textField)
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            textField.window?.selectKeyView(preceding: textField)
            return true
        default:
            return false
        }
    }
}
