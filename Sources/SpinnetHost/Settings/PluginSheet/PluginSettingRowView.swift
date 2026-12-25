import AppKit
import SpinnetCore

/// One setting of a Plugin: its name, its control, and under them what is
/// wrong with it or what to allow for it.
final class PluginSettingRowView: PrivacyLayoutView {
    /// A row of a card, or one under the choice that uses it.
    enum Style { case card, nested }

    static let choiceIndent = HostStyle.Settings.Space.s4 + SettingsCheckView.side + HostStyle.Settings.Space.s3
    private static let popUpWidth: CGFloat = 176
    private static let fieldWidth: CGFloat = 280

    let key: String
    private let field: CommandConfigurationField
    private let model: PluginSettingsModel
    private let style: Style
    private let title: HostLabel
    private var editor = NSView()
    private var refresh: () -> Void = {}
    private let problem = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refused)
    private let question = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.label)
    private lazy var allow = HostCapsuleButton(title: localized("Allow"), role: .accent, height: HostStyle.Settings.Control.sm) { [model, key] in
        model.allowHost(for: key)
    }
    private var pause: DispatchWorkItem?

    init(_ field: CommandConfigurationField, model: PluginSettingsModel, style: Style) {
        self.field = field
        self.model = model
        self.style = style
        key = field.key ?? ""
        title = HostLabel(field.displayTitle, style: style == .card ? HostStyle.Settings.Font.body : HostStyle.Settings.Font.bodyRegular)
        super.init()
        spokenRole = .group
        setAccessibilityLabel(field.group.map { "\($0) \(field.displayTitle)" } ?? field.displayTitle)
        makeEditor()
        for view in [title, editor, problem, question, allow] as [NSView] { addSubview(view) }
        update()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The view to focus when this setting needs the user.
    var focusTarget: NSView { (editor as? CredentialFieldView)?.fieldInUse ?? editor }

    func update() {
        refresh()
        let wrong = model.problem(for: field)
        let host = wrong == nil ? model.hostToAllow(for: key) : nil
        let name = model.manifest.name
        let missing = model.missingFields.contains { $0.key == key }
        problem.text = wrong ?? ""
        problem.isHidden = wrong == nil
        question.text = host.map { localized("Let \(name) contact \($0)?") } ?? ""
        question.isHidden = host == nil
        allow.isHidden = host == nil
        allow.accessibleName = host.map { localized("Allow \(name) to contact \($0)") }
        let edge = wrong != nil ? HostStyle.Chrome.refused : missing ? HostStyle.Status.needsAttention : nil
        (editor as? ConfigurationTextFieldView)?.edgeColor = edge
        if let credential = editor as? CredentialFieldView {
            credential.edgeColor = edge
            credential.hint = missing ? localized("Needed to use \(field.group ?? name)") : field.placeholder ?? localized("Not set")
        } else if let text = editor as? ConfigurationTextFieldView {
            text.placeholderString = field.placeholder ?? (missing ? localized("Needed to use \(field.group ?? name)") : "")
        }
        invalidatePrivacyLayout()
    }

    // MARK: Editors

    private func makeEditor() {
        let (model, key, field) = (self.model, self.key, self.field)
        switch field.kind {
        case .choice:
            let popUp = SettingsCapsulePopUpButton(label: field.displayTitle, titles: field.choices.map { field.displayTitle(forChoice: $0) },
                                                   selectedIndex: -1) { index in
                model.set(.string(field.choices[index]), for: key)
                model.history.seal()
            }
            editor = popUp
            refresh = { [weak popUp] in
                let index = field.choices.firstIndex(of: model.text(key)) ?? -1
                if popUp?.selectedIndex != index { popUp?.selectedIndex = index }
            }
        case .toggle:
            let toggle = GeneralSettingsToggle(label: field.displayTitle) { model.set(.bool($0), for: key); model.history.seal() }
            editor = toggle
            refresh = { [weak toggle] in toggle?.isOn = model.shown(key) == .bool(true) }
        case .folder, .file:
            let resource = ResourcePathFieldView(kind: field.kind, value: model.text(key)) { [weak self] in self?.typed($0) }
            editor = resource
            refresh = { [weak resource] in resource?.updateValue(model.text(key)) }
        case .multilineText:
            let text = ConfigurationTextEditorView(text: model.text(key), placeholder: field.placeholder ?? "", tabMovesFocus: true) { [weak self] in
                self?.typed($0)
            }
            text.showFieldBox()
            text.textView.setAccessibilityLabel(field.displayTitle)
            editor = text
            refresh = { [weak text] in text?.updateText(model.text(key)) }
        case .credential:
            let reference = { model.text(key) }
            let credential = CredentialFieldView(secret: model.secret(for: reference()), placeholder: field.placeholder) {
                model.typeSecret($0, for: reference())
            }
            credential.onCommit = { model.endEditingSecret(reference()) }
            editor = credential
            refresh = { [weak credential] in credential?.updateSecret(model.secret(for: reference())) }
        default:
            let text = ConfigurationTextFieldView(text: model.text(key), placeholder: field.placeholder ?? "") { [weak self] in self?.typed($0) }
            text.onCommit = { [weak self] in self?.endedTyping() }
            text.setAccessibilityLabel(field.displayTitle)
            editor = text
            refresh = { [weak text] in text?.updateText(model.text(key)) }
        }
    }

    /// Stores what was typed once the typing pauses.
    private func typed(_ text: String) {
        model.type(text, for: key)
        pause?.cancel()
        let work = DispatchWorkItem { [model, key] in model.settle(key) }
        pause = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func endedTyping() {
        pause?.cancel()
        model.endEditing(key)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { pause?.cancel() }
    }

    // MARK: Layout

    private func editorSize(within width: CGFloat) -> NSSize {
        switch editor {
        case is GeneralSettingsToggle: return editor.intrinsicContentSize
        case let popUp as SettingsCapsulePopUpButton:
            let size = popUp.intrinsicContentSize
            return NSSize(width: min(width, style == .card ? max(size.width, Self.popUpWidth) : size.width), height: size.height)
        default:
            let field = style == .card && !(editor is ConfigurationTextEditorView) ? min(width, Self.fieldWidth) : width
            return NSSize(width: field, height: (editor as? PluginSheetMeasuring)?.size(forWidth: field).height ?? editor.intrinsicContentSize.height)
        }
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let gap = HostStyle.Settings.Space.s3
        let nested = style == .nested
        let leading = nested ? Self.choiceIndent : inset
        let padding = nested ? HostStyle.Settings.Space.s1 : HostStyle.Settings.Space.s2
        let least = nested ? HostStyle.Settings.Control.md : HostStyle.Settings.Control.lg
        let isBelow = editor is ConfigurationTextEditorView && !nested
        let available = width - leading - inset
        let titleWidth: CGFloat, size: NSSize, x: CGFloat
        if nested {
            titleWidth = PluginAccessDetailsView.labelColumn
            size = editorSize(within: available - titleWidth - gap)
            x = leading + titleWidth + gap
        } else {
            size = editorSize(within: available)
            titleWidth = isBelow ? available : max(1, available - size.width - gap)
            x = width - inset - size.width
        }
        let titleHeight = title.size(forWidth: titleWidth).height
        var y: CGFloat
        if isBelow {
            place(title, x: leading, y: padding, width: titleWidth, height: titleHeight, placing: placing)
            y = padding + titleHeight + HostStyle.Settings.Space.s2
            place(editor, x: leading, y: y, width: available, height: size.height, placing: placing)
            y += size.height + padding
        } else {
            let line = max(least, max(size.height, titleHeight) + 2 * padding)
            // A tall control keeps the name on its first line.
            let titleY = size.height > HostStyle.Settings.Control.md ? padding + (HostStyle.Settings.Control.sm - titleHeight) / 2 : (line - titleHeight) / 2
            place(title, x: leading, y: titleY, width: titleWidth, height: titleHeight, placing: placing)
            place(editor, x: x, y: (line - size.height) / 2, width: size.width, height: size.height, placing: placing)
            y = line
        }
        let noteWidth = max(1, width - x - inset)
        if !problem.isHidden {
            let height = problem.size(forWidth: noteWidth).height
            place(problem, x: x, y: y, width: noteWidth, height: height, placing: placing)
            y += height + HostStyle.Settings.Space.s2
        } else if !question.isHidden {
            let button = allow.intrinsicContentSize
            let textWidth = max(1, noteWidth - button.width - gap)
            let height = question.size(forWidth: textWidth).height
            let line = max(button.height, height)
            place(question, x: x, y: y + (line - height) / 2, width: textWidth, height: height, placing: placing)
            place(allow, x: width - inset - button.width, y: y + (line - button.height) / 2, width: button.width, height: button.height, placing: placing)
            y += line + HostStyle.Settings.Space.s2
        }
        return y
    }
}

/// A 16-point check box: the accent with a tick when it is on.
final class SettingsCheckView: HostView {
    static let side: CGFloat = 16
    private let tick = HostIconView(.check, size: 14, color: .white)
    var isOn = false {
        didSet {
            tick.isHidden = !isOn
            refreshLayerColors()
        }
    }

    override init() {
        super.init()
        setAccessibilityElement(false)
        layer?.cornerRadius = 5
        layer?.cornerCurve = .continuous
        tick.isHidden = true
        addSubview(tick)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.side, height: Self.side) }

    override func updateLayerColors() {
        layer?.backgroundColor = isOn ? HostStyle.accent.cgColor : HostStyle.quietFill(0.10).cgColor
        layer?.borderWidth = HostStyle.increaseContrast ? 1 : 0
        layer?.borderColor = HostStyle.quietFill(0.4).cgColor
    }

    override func layout() {
        super.layout()
        tick.frame = NSRect(x: (bounds.width - tick.size) / 2, y: (bounds.height - tick.size) / 2, width: tick.size, height: tick.size)
    }
}
