import AppKit
import SpinnetCore

protocol PluginPageFocusTarget: NSView {
    var component: String { get }
}

extension PluginPageModel {
    static func focus(_ view: NSView?) {
        guard let view, let window = view.window, window.firstResponder !== view,
              (window.firstResponder as? NSText)?.delegate as? NSView !== view else { return }
        window.makeFirstResponder(view)
    }
}

/// The Plugin's answers never write into this field except when it is new or
/// reset. Arrow keys, Return and Tab go to the page only when no composition is
/// open: the input method sees every key first.
struct PageTextField {
    let model: PluginPageModel
    let field: PluginPageTextField
    let revision: Int

    func makeCoordinator() -> Coordinator { Coordinator(model: model, id: field.id) }

    func makeView(coordinator: Coordinator) -> PageNSTextField {
        let view = PageNSTextField(string: model.text(of: field.id))
        view.component = field.id
        view.model = model
        view.isBordered = false
        view.drawsBackground = false
        view.usesSingleLineMode = true
        view.cell?.isScrollable = true
        view.cell?.wraps = false
        view.lineBreakMode = .byClipping
        view.font = .systemFont(ofSize: NSFont.systemFontSize)
        view.delegate = coordinator
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        coordinator.revision = revision
        model.register(view)
        let id = field.id
        model.registerCaret(of: id) { [weak view] in
            guard let editor = view?.currentEditor() else { return nil }
            let range = editor.selectedRange
            return PluginPageCaret(location: range.location, length: range.length)
        }
        return view
    }

    func updateView(_ view: PageNSTextField, coordinator: Coordinator) {
        view.placeholderString = field.placeholder
        view.setAccessibilityLabel(field.title)
        view.setAccessibilityHelp(field.status)
        guard coordinator.revision != revision else { return }
        coordinator.revision = revision
        // A composition is never replaced; the memory already kept the text.
        if let editor = view.currentEditor() as? NSTextView, editor.hasMarkedText() { return }
        let text = model.text(of: field.id)
        guard view.stringValue != text else { return }
        view.stringValue = text
        if let editor = view.currentEditor() {
            let caret = model.caret(of: field.id) ?? .end(of: text)
            editor.selectedRange = NSRange(location: min(caret.location, text.utf16.count), length: 0)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let model: PluginPageModel
        let id: String
        var revision = 0

        init(model: PluginPageModel, id: String) {
            self.model = model
            self.id = id
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextField else { return }
            if let editor = view.currentEditor() as? NSTextView, editor.hasMarkedText() {
                model.compositionChanged(id, isComposing: true)
                return
            }
            let range = view.currentEditor()?.selectedRange
            model.textChanged(id, to: view.stringValue,
                              caret: range.map { PluginPageCaret(location: $0.location, length: $0.length) })
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            // The input method has every key first; a command reaching here
            // with marked text left is the input method's business too.
            guard !textView.hasMarkedText() else { return false }
            switch selector {
            case #selector(NSResponder.moveUp(_:)):
                return model.searchFieldKey(.up, in: id)
            case #selector(NSResponder.moveDown(_:)):
                return model.searchFieldKey(.down, in: id)
            case #selector(NSResponder.moveLeft(_:)):
                return model.searchFieldKey(.left, in: id)
            case #selector(NSResponder.moveRight(_:)):
                return model.searchFieldKey(.right, in: id)
            case #selector(NSResponder.insertNewline(_:)):
                model.returnPressed(in: id)
                return true
            case #selector(NSResponder.insertTab(_:)):
                model.moveFocus(from: id, forward: true)
                return true
            case #selector(NSResponder.insertBacktab(_:)):
                model.moveFocus(from: id, forward: false)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                model.close()
                return true
            default:
                return false
            }
        }
    }
}

final class PageNSTextField: HostPlainTextField, PluginPageFocusTarget {
    var component = ""
    weak var model: PluginPageModel?

    var usesPageAccessibility = false
    var pageTitleElement: NSTextField?
    var pageHelp: String?

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if usesPageAccessibility {
            switch attribute {
            case .role: return NSAccessibility.Role.textField.rawValue
            case .children: return []
            case .description, .title: return nil
            case .help: return pageHelp
            case .value: return stringValue
            default: break
            }
        }
        return super.accessibilityAttributeValue(attribute)
    }

    override func accessibilityFrame() -> NSRect {
        guard usesPageAccessibility, let window else { return super.accessibilityFrame() }
        return window.convertToScreen(convert(bounds.insetBy(dx: 2, dy: 0), to: nil))
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        model?.didFocus(component)
        if let editor = currentEditor(), let model {
            let caret = model.caret(of: component) ?? .end(of: stringValue)
            let length = stringValue.utf16.count
            let location = min(caret.location, length)
            editor.selectedRange = NSRange(location: location, length: min(caret.length, length - location))
        }
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        model?.viewAppeared(self)
    }
}

struct PageChoiceField {
    let model: PluginPageModel
    let field: PluginPageChoiceField
    let value: String

    func makeView() -> PagePopUpButton {
        let view = PagePopUpButton()
        view.component = field.id
        view.model = model
        view.target = view
        view.action = #selector(PagePopUpButton.chose(_:))
        view.setContentHuggingPriority(.required, for: .horizontal)
        model.register(view)
        return view
    }

    func updateView(_ view: PagePopUpButton) {
        let titles = field.choices.map(\.title)
        if view.itemTitles != titles {
            view.removeAllItems()
            view.addItems(withTitles: titles)
            view.invalidateIntrinsicContentSize()
            view.needsLayout = true
        }
        view.values = field.choices.map(\.value)
        if let index = field.choices.firstIndex(where: { $0.value == value }), view.indexOfSelectedItem != index {
            view.selectItem(at: index)
        }
        view.setAccessibilityLabel(field.title)
    }
}

final class PagePopUpButton: PluginPopUpButton, PluginPageFocusTarget {
    var component = ""
    var values: [String] = []
    weak var model: PluginPageModel?

    var usesPageAccessibility = false
    var pageTitleElement: NSTextField?

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if usesPageAccessibility {
            switch attribute {
            case .role: return NSAccessibility.Role.popUpButton.rawValue
            case .children: return []
            case .description, .title: return nil
            case .value: return titleOfSelectedItem
            default: break
            }
        }
        return super.accessibilityAttributeValue(attribute)
    }

    override func accessibilityFrame() -> NSRect {
        guard usesPageAccessibility, let window else { return super.accessibilityFrame() }
        return window.convertToScreen(convert(bounds, to: nil))
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        model?.didFocus(component)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 48 {
            model?.moveFocus(from: component, forward: !event.modifierFlags.contains(.shift))
        } else {
            super.keyDown(with: event)
        }
    }

    @objc func chose(_ sender: Any?) {
        guard values.indices.contains(indexOfSelectedItem) else { return }
        model?.choose(values[indexOfSelectedItem], in: component)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        model?.viewAppeared(self)
    }
}

struct PageMultilineTextField {
    let model: PluginPageModel
    let field: PluginPageMultilineTextField
    let revision: Int

    static let minimumHeight: CGFloat = 64
    static let maximumHeight: CGFloat = 160

    func makeCoordinator() -> Coordinator { Coordinator(model: model, id: field.id) }

    func makeView(coordinator: Coordinator) -> NSScrollView {
        let textView = PageNSTextView()
        textView.component = field.id
        textView.model = model
        let text = model.text(of: field.id)
        let scrollView = FocusMovingTextEditor.makeScrollView(text: text, placeholder: field.placeholder ?? "",
                                                            delegate: coordinator, textView: textView)
        let caret = model.caret(of: field.id) ?? .end(of: text)
        let length = text.utf16.count
        let location = min(caret.location, length)
        textView.setSelectedRange(NSRange(location: location, length: min(caret.length, length - location)))
        coordinator.revision = revision
        coordinator.observeScrolling(of: scrollView)
        model.register(textView)
        let id = field.id
        model.registerCaret(of: id) { [weak textView] in
            guard let range = textView?.selectedRange() else { return nil }
            return PluginPageCaret(location: range.location, length: range.length)
        }
        if let offset = model.scrollOffset(of: id) {
            DispatchQueue.main.async { [weak scrollView] in
                guard let scrollView else { return }
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
        return scrollView
    }

    func updateView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        guard let textView = scrollView.documentView as? PageNSTextView else { return }
        let placeholder = field.placeholder ?? ""
        if textView.placeholder != placeholder { textView.placeholder = placeholder }
        textView.setAccessibilityLabel(field.title)
        textView.setAccessibilityHelp(field.status)
        guard coordinator.revision != revision else { return }
        coordinator.revision = revision
        // A composition is never replaced; the memory already kept the text.
        guard !textView.hasMarkedText() else { return }
        let text = model.text(of: field.id)
        guard textView.string != text else { return }
        textView.string = text
        let caret = model.caret(of: field.id) ?? .end(of: text)
        textView.setSelectedRange(NSRange(location: min(caret.location, text.utf16.count), length: 0))
        scrollView.invalidateIntrinsicContentSize()
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: PluginPageModel
        let id: String
        var revision = 0
        private var scrolling: NSObjectProtocol?

        init(model: PluginPageModel, id: String) {
            self.model = model
            self.id = id
        }

        deinit {
            if let scrolling { NotificationCenter.default.removeObserver(scrolling) }
        }

        func observeScrolling(of scrollView: NSScrollView) {
            scrollView.contentView.postsBoundsChangedNotifications = true
            scrolling = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                                               object: scrollView.contentView, queue: .main) { [weak self] note in
                guard let self, let clip = note.object as? NSClipView else { return }
                let offset = clip.bounds.origin.y
                self.model.scrolled(self.id, to: offset)
            }
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            guard let replacementString else { return true }
            let next = (textView.string as NSString).replacingCharacters(in: range, with: replacementString)
            return model.takes(next, in: id)
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            textView.enclosingScrollView?.invalidateIntrinsicContentSize()
            if textView.hasMarkedText() {
                model.compositionChanged(id, isComposing: true)
                return
            }
            let range = textView.selectedRange()
            model.textChanged(id, to: textView.string, caret: PluginPageCaret(location: range.location, length: range.length))
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            // The input method has every key first; a command reaching here
            // with marked text left is the input method's business too.
            guard !textView.hasMarkedText() else { return false }
            switch selector {
            case #selector(NSResponder.insertTab(_:)):
                model.moveFocus(from: id, forward: true)
            case #selector(NSResponder.insertBacktab(_:)):
                model.moveFocus(from: id, forward: false)
            case #selector(NSResponder.cancelOperation(_:)):
                model.close()
            default:
                return false
            }
            return true
        }
    }
}

final class PageNSTextView: FocusMovingTextEditor.PlaceholderTextView, PluginPageFocusTarget {
    var component = ""
    weak var model: PluginPageModel?

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        model?.didFocus(component)
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        model?.viewAppeared(self)
    }
}

struct PageToggleField {
    let model: PluginPageModel
    let field: PluginPageToggleField
    let isOn: Bool

    func makeView() -> PageCheckbox {
        let view = PageCheckbox()
        view.setButtonType(.switch)
        view.component = field.id
        view.model = model
        view.target = view
        view.action = #selector(PageCheckbox.flipped(_:))
        view.setContentHuggingPriority(.required, for: .horizontal)
        model.register(view)
        return view
    }

    func updateView(_ view: PageCheckbox) {
        if view.title != field.title { view.title = field.title }
        let state: NSControl.StateValue = isOn ? .on : .off
        if view.state != state { view.state = state }
    }
}

final class PageCheckbox: NSButton, PluginPageFocusTarget {
    var component = ""
    weak var model: PluginPageModel?

    var usesPageAccessibility = false

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if usesPageAccessibility {
            switch attribute {
            case .role: return NSAccessibility.Role.checkBox.rawValue
            case .children: return []
            case .description, .title: return title
            case .value: return state.rawValue
            default: break
            }
        }
        return super.accessibilityAttributeValue(attribute)
    }

    override func accessibilityFrame() -> NSRect {
        guard usesPageAccessibility, let window else { return super.accessibilityFrame() }
        return window.convertToScreen(convert(bounds, to: nil))
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        model?.didFocus(component)
        return true
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 48: model?.moveFocus(from: component, forward: !event.modifierFlags.contains(.shift))
        case 53: model?.close()
        default: super.keyDown(with: event)
        }
    }

    @objc func flipped(_ sender: Any?) {
        model?.setToggle(state == .on, in: component)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        model?.viewAppeared(self)
    }
}
