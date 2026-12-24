import AppKit
import SpinnetCore

/// The Plugin View's form: its fields 12 points apart, each label 5 points
/// above its editor (except toggles), and the trailing Submit button when
/// the form does not submit on Return. ⌘↩ submits either way.
final class PluginViewFormView: PageLayoutView {
    private struct FieldID: Equatable {
        let key: String
        let kind: CommandConfigurationFieldKind
    }

    private enum Editor {
        case toggle(PluginViewFormCheckBox)
        case choice(PluginViewPopUpButton, [PluginViewChoice])
        case multiline(ConfigurationTextEditorView)
        case text(PluginViewTextFieldBoxView)

        var view: NSView {
            switch self {
            case .toggle(let view): return view
            case .choice(let view, _): return view
            case .multiline(let view): return view
            case .text(let view): return view
            }
        }

        /// The box of a field to type in.
        var fieldBox: PluginFieldBoxView? {
            switch self {
            case .toggle, .choice: return nil
            case .multiline(let view): return view.fieldBox
            case .text(let view): return view.box
            }
        }

        var keyStop: NSView {
            switch self {
            case .toggle(let view): return view
            case .choice(let view, _): return view
            case .multiline(let view): return view.textView
            case .text(let view): return view.textField
            }
        }

        var focusTarget: NSView? {
            switch self {
            case .toggle, .choice: return nil
            case .multiline(let view): return view.textView
            case .text(let view): return view.textField
            }
        }
    }

    private final class Row {
        let id: FieldID
        let caption: HostLabel?
        var editor: Editor

        init(id: FieldID, caption: HostLabel?, editor: Editor) {
            self.id = id
            self.caption = caption
            self.editor = editor
        }
    }

    private let model: PluginViewModel
    private var rows: [Row] = []
    private var submitButton: PluginActionButton?
    private var hasInstalledInitialFocus = false

    init(model: PluginViewModel) {
        self.model = model
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update() {
        guard let form = model.description.form else {
            isHidden = true
            clearRows()
            removeSubmitButton()
            invalidatePageLayout()
            return
        }
        isHidden = false

        var existingByKey: [String: Row] = [:]
        for row in rows { existingByKey[row.id.key] = row }

        var nextRows: [Row] = []
        var keptKeys = Set<String>()
        for field in form.fields {
            let id = FieldID(key: field.key, kind: field.kind)
            if let existing = existingByKey[field.key], existing.id == id {
                updateRow(existing, field: field, submitsOnReturn: form.submitsOnReturn)
                nextRows.append(existing)
                keptKeys.insert(field.key)
            } else {
                let created = makeRow(id: id, field: field)
                updateRow(created, field: field, submitsOnReturn: form.submitsOnReturn)
                nextRows.append(created)
            }
        }

        for row in rows where !keptKeys.contains(row.id.key) {
            row.caption?.removeFromSuperview()
            row.editor.view.removeFromSuperview()
        }
        rows = nextRows
        for row in rows {
            if let caption = row.caption, caption.superview !== self { addSubview(caption) }
            if row.editor.view.superview !== self { addSubview(row.editor.view) }
        }

        let boxes = rows.compactMap(\.editor.fieldBox)
        for box in boxes { box.ringsWhenFocused = boxes.count > 1 }

        if form.submitsOnReturn {
            removeSubmitButton()
        } else {
            let help = "\(form.submitTitle) (⌘↩)"
            if let button = submitButton {
                button.title = form.submitTitle
                button.toolTip = help
                button.setAccessibilityHelp(help)
                button.setAccessibilityLabel(form.submitTitle)
            } else {
                let button = PluginActionButton(title: form.submitTitle, prominent: true) { [weak model] in
                    model?.submit()
                }
                button.toolTip = help
                button.setAccessibilityHelp(help)
                button.setAccessibilityLabel(form.submitTitle)
                // Never set keyEquivalent = "\r": AppKit would make it the default button.
                addSubview(button)
                submitButton = button
            }
        }

        var order: [NSView] = []
        for row in rows { order.append(row.editor.view) }
        if let submitButton { order.append(submitButton) }
        setAccessibilityChildren(order)
        let keyStops = rows.map(\.editor.keyStop) + (submitButton.map { [$0] } ?? [])
        for index in keyStops.indices {
            keyStops[index].nextKeyView = index + 1 < keyStops.count ? keyStops[index + 1] : keyStops.first
        }
        invalidatePageLayout()
    }

    func installInitialFocus(in window: NSWindow) {
        guard !hasInstalledInitialFocus else { return }
        hasInstalledInitialFocus = true
        guard let target = rows.compactMap(\.editor.focusTarget).first else { return }
        window.initialFirstResponder = target
        _ = window.makeFirstResponder(target)
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        guard !isHidden else { return .zero }
        return NSSize(width: width, height: arrange(width: width, placing: false))
    }

    override func layout() {
        super.layout()
        guard !isHidden else { return }
        _ = arrange(width: bounds.width, placing: true)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !isHiddenOrHasHiddenAncestor, model.description.form != nil else { return false }
        let significant: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
        let chars = event.charactersIgnoringModifiers
        if event.modifierFlags.intersection(significant) == .command, chars == "\r" || chars == "\u{03}" {
            if !event.isARepeat { model.submit() }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        var y: CGFloat = 0
        for (index, row) in rows.enumerated() {
            if index > 0 { y += PluginUIStyle.formRowSpacing }
            if let caption = row.caption {
                let captionSize = caption.size(forWidth: width)
                if placing { place(caption, y: y, size: captionSize) }
                y += captionSize.height + PluginUIStyle.fieldLabelGap
            }
            let editorSize = size(of: row.editor, width: width)
            if placing { placeEditor(row.editor, y: y, size: editorSize) }
            y += editorSize.height
        }
        if let submitButton {
            if !rows.isEmpty { y += PluginUIStyle.formRowSpacing }
            let size = submitButton.intrinsicContentSize
            if placing { place(submitButton, x: width - size.width, y: y, size: size) }
            y += size.height
        } else if !rows.isEmpty {
            // SwiftUI keeps a 0-height hidden shortcut button in the VStack(spacing: 8).
            y += 8
        }
        return y
    }

    private func placeEditor(_ editor: Editor, y: CGFloat, size: NSSize) {
        switch editor {
        case .toggle(let view):
            place(view, y: y, size: size)
        case .choice(let view, _):
            let rect = NSRect(x: 0, y: pixelRounded(y), width: size.width, height: size.height)
            view.frame = view.frame(forAlignmentRect: rect)
        case .multiline(let view):
            place(view, y: y, size: size)
        case .text(let view):
            place(view, y: y, size: size)
        }
    }

    private func size(of editor: Editor, width: CGFloat) -> NSSize {
        switch editor {
        case .toggle(let box):
            return box.size(forWidth: width)
        case .choice(let popUp, _):
            let size = popUp.alignmentRect(forFrame: NSRect(origin: .zero, size: popUp.intrinsicContentSize)).size
            return NSSize(width: min(width, size.width), height: size.height)
        case .multiline(let view):
            return view.size(forWidth: width)
        case .text(let view):
            return view.size(forWidth: width)
        }
    }

    private func makeRow(id: FieldID, field: PluginViewField) -> Row {
        let key = field.key
        let caption: HostLabel? = field.kind == .toggle ? nil : {
            let label = HostLabel(field.title, style: HostTextStyle(size: 12, weight: .semibold), color: PluginUIStyle.fieldLabel)
            label.accessibilityKind = .hidden
            return label
        }()
        let editor: Editor
        switch field.kind {
        case .toggle:
            let box = PluginViewFormCheckBox(title: field.title) { [weak model] isOn in
                model?.edit(key, to: .bool(isOn))
            }
            editor = .toggle(box)
        case .choice:
            let popUp = PluginViewPopUpButton(spokenTitle: field.title, titles: field.choices.map(\.title)) { [weak self] index in
                guard let self, let row = self.rows.first(where: { $0.id.key == key }),
                      case .choice(_, let choices) = row.editor, choices.indices.contains(index) else { return }
                self.model.edit(key, to: .string(choices[index].value))
            }
            editor = .choice(popUp, field.choices)
        case .multilineText:
            let view = ConfigurationTextEditorView(
                text: model.text(of: key), placeholder: field.placeholder ?? "", tabMovesFocus: true,
                onChange: { [weak model] in model?.edit(key, to: .string($0)) }
            )
            view.showFieldBox()
            editor = .multiline(view)
        default:
            let view = PluginViewTextFieldBoxView(
                text: model.text(of: key),
                onChange: { [weak model] in model?.edit(key, to: .string($0)) },
                onSubmit: { [weak model] in model?.submit() }
            )
            editor = .text(view)
        }
        return Row(id: id, caption: caption, editor: editor)
    }

    private func updateRow(_ row: Row, field: PluginViewField, submitsOnReturn: Bool) {
        let key = field.key
        row.caption?.text = field.title
        switch row.editor {
        case .toggle(let box):
            box.title = field.title
            box.state = model.values[key] == .bool(true) ? .on : .off
        case .choice(let popUp, _):
            row.editor = .choice(popUp, field.choices)
            popUp.update(spokenTitle: field.title, titles: field.choices.map(\.title))
            let selected = model.text(of: key)
            if let index = field.choices.firstIndex(where: { $0.value == selected }), popUp.indexOfSelectedItem != index {
                popUp.selectItem(at: index)
            }
        case .multiline(let view):
            if let placeholderView = view.textView as? FocusMovingTextEditor.PlaceholderTextView {
                placeholderView.placeholder = field.placeholder ?? ""
            }
            view.textView.enclosingScrollView?.setAccessibilityLabel(field.title)
            if let delegate = view.textView.delegate as? FocusMovingTextEditor.TextDelegate {
                delegate.onReturn = submitsOnReturn ? { [weak model] in model?.submit() } : nil
            }
            let isEditing = view.window?.firstResponder === view.textView
            if !isEditing, !view.textView.hasMarkedText() { view.updateText(model.text(of: key)) }
        case .text(let view):
            view.update(title: field.title, placeholder: field.placeholder ?? "", text: model.text(of: key),
                        status: field.status, accent: field.accent)
        }
    }

    private func clearRows() {
        for row in rows {
            row.caption?.removeFromSuperview()
            row.editor.view.removeFromSuperview()
        }
        rows.removeAll()
    }

    private func removeSubmitButton() {
        submitButton?.removeFromSuperview()
        submitButton = nil
    }
}
