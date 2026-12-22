import AppKit

/// About's Activation card for both source builds and Official Builds.
final class ActivationSectionView: HostView {
    private let activation: ActivationModel
    private let status = HostLabel(style: HostStyle.Settings.Font.body)
    private let remaining = SettingsStatusPill(text: "", tone: .attention)
    private lazy var statusLine = PluginLibraryLine([status, remaining], spacing: HostStyle.Settings.Space.s3, flexible: 0)
    private let serial = HostLabel(color: HostStyle.Chrome.secondary)
    private let statusRows = GeneralSettingsStack(verticalInset: HostStyle.Settings.Space.s2, spacing: HostStyle.Settings.Space.s1)
    private let formRows = GeneralSettingsStack()
    private let errorLabel = GeneralSettingsSymbolLabel(font: .systemFont(ofSize: 12), color: .systemRed, spacing: 8)
    private let form: ActivationCodeForm

    init(activation: ActivationModel, openURL: @escaping (URL) -> Bool) {
        self.activation = activation
        form = ActivationCodeForm(activation: activation, openURL: openURL)
        super.init()
        serial.isSelectable = true
        statusRows.addRow(statusLine)
        statusRows.heightAnchor.constraint(greaterThanOrEqualToConstant: HostStyle.Settings.Control.lg).isActive = true
        statusRows.addRow(serial)

        errorLabel.combineAccessibility = true
        formRows.addRow(AboutSettingsHairline(), after: HostStyle.Settings.Space.s2)
        formRows.addRow(form)
        formRows.addRow(errorLabel, after: 12)
        let errorBottom = NSView()
        errorBottom.heightAnchor.constraint(equalToConstant: 0).isActive = true
        formRows.addRow(errorBottom)

        let rows = GeneralSettingsStack(horizontalInset: HostStyle.Settings.Space.s4)
        rows.addRow(statusRows)
        rows.addRow(formRows)
        let card = SettingsCardView()
        card.contentView.pinGeneralContent(rows)
        pinGeneralContent(card)

        NotificationCenter.default.addObserver(self, selector: #selector(focusCodeField),
                                               name: ActivationModel.focusCodeField, object: nil)
        observe(activation)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { activation.refresh() }
    }

    override func applyModelState() {
        if case .trial(let days) = activation.state {
            status.text = localized("Trial")
            remaining.text = days == 1 ? localized("1 day left") : localized("\(days) days left")
            remaining.tone = .attention
            remaining.isHidden = false
        } else {
            status.text = activation.statusText
            remaining.text = ""
            remaining.isHidden = true
        }
        status.setAccessibilityHelp(activation.statusText)
        statusLine.invalidateIntrinsicContentSize()
        if case .activated(let code) = activation.state {
            serial.attributedText = NSAttributedString(string: localized("Serial \(code.displaySerial)"),
                                                       attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)])
            serial.isHidden = false
        } else {
            serial.isHidden = true
        }
        formRows.isHidden = !activation.acceptsCode
        form.update()
        if let error = activation.activationError {
            errorLabel.setText(error, symbol: "exclamationmark.triangle.fill")
        }
        errorLabel.isHidden = activation.activationError == nil
        formRows.setCustomSpacing(activation.activationError == nil ? HostStyle.Settings.Space.s2 : 6, after: form)
    }

    @objc private func focusCodeField() {
        guard window != nil, activation.acceptsCode else { return }
        form.focusCodeField()
    }
}

/// Buy Spinnet… and Activate, grouped at the trailing edge as the About
/// board draws them. The code field stays out of the row until Activate is
/// clicked (or Activate Spinnet… asks for it); a draft or an error keeps it
/// in view.
private final class ActivationCodeForm: HostView {
    private let activation: ActivationModel
    /// The person asked to enter a code: Activate revealed the field.
    private(set) var isEntering = false
    private let field: ActivationCodeField
    private let activateButton: PanelPillButton
    private let buyButton: PanelPillButton?
    private let spacing: CGFloat = 8
    private let buttonTop: CGFloat = 0

    init(activation: ActivationModel, openURL: @escaping (URL) -> Bool) {
        self.activation = activation
        field = ActivationCodeField(activation: activation)
        activateButton = PanelPillButton(title: localized("Activate"), prominent: true) {}
        buyButton = activation.purchaseURL.map { url in
            PanelPillButton(title: localized("Buy Spinnet…"), prominent: false) { _ = openURL(url) }
        }
        super.init()
        activateButton.actionHandler = { [weak self] in self?.activateOrReveal() }
        activateButton.keyEquivalentModifierMask = []
        addSubview(field)
        for button in buttons { addSubview(button) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The field is in the row: asked for, or holding a draft or an error.
    var showsField: Bool {
        activation.acceptsCode && (isEntering || !activation.codeDraft.isEmpty || activation.activationError != nil)
    }

    func update() {
        if !activation.acceptsCode { isEntering = false }
        field.updateDraft()
        field.isHidden = !showsField
        let isDefault = activation.acceptsCode && showsField
        let shortcut = isDefault ? "\r" : ""
        if activateButton.keyEquivalent != shortcut { activateButton.keyEquivalent = shortcut }
        if isDefault {
            window?.defaultButtonCell = activateButton.cell as? NSButtonCell
        } else {
            clearDefaultButton()
        }
        // Before the field shows, Activate opens it; after, it needs a code.
        activateButton.isEnabled = !showsField
            || !activation.codeDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private func activateOrReveal() {
        guard showsField else {
            revealField()
            return
        }
        activation.activate()
    }

    /// Brings the code field into the row and puts the cursor in it.
    func revealField() {
        guard activation.acceptsCode else { return }
        isEntering = true
        update()
        superview?.needsLayout = true
        window?.contentView?.layoutSubtreeIfNeeded()
        field.focus()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window {
            clearDefaultButton()
            isEntering = false
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { update() }
    }

    func focusCodeField() { revealField() }

    private func clearDefaultButton() {
        if window?.defaultButtonCell === activateButton.cell { window?.defaultButtonCell = nil }
    }

    private var buttons: [PanelPillButton] { [buyButton].compactMap { $0 } + [activateButton] }

    private var fieldWidth: CGFloat {
        max(1, (bounds.width > 0 ? bounds.width : 600)
            - buttons.reduce(0) { $0 + $1.intrinsicContentSize.width + spacing })
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric,
               height: max(showsField ? field.height(forWidth: fieldWidth) : 0,
                           buttonTop + activateButton.intrinsicContentSize.height))
    }

    override func applyModelState() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        field.frame = NSRect(x: 0, y: 0, width: fieldWidth, height: field.height(forWidth: fieldWidth))
        // The buttons keep the trailing edge whether or not the field shows.
        var x = fieldWidth
        for button in buttons {
            let size = button.intrinsicContentSize
            x += spacing
            placeAboutPill(button, at: NSPoint(x: x, y: buttonTop), titleRoundsUp: buyButton != nil)
            x += size.width
        }
    }
}

private final class ActivationCodeField: HostView, NSTextViewDelegate {
    private let activation: ActivationModel
    private let editor = ActivationCodeTextView()
    private let scroll = ActivationCodeScrollView()
    private let prompt = HostLabel(
        "SPN1-…", // Not localized: the code format
        color: HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.75, darkAlpha: 0.8)
    )
    private let measurement = HostLabel()
    private let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private let horizontalInset: CGFloat = 10
    private let verticalInset: CGFloat = 7

    init(activation: ActivationModel) {
        self.activation = activation
        super.init()
        layer?.cornerRadius = HostStyle.Settings.Radius.xs
        layer?.cornerCurve = .continuous
        prompt.attributedText = NSAttributedString(string: prompt.text, attributes: [.font: font])
        prompt.accessibilityKind = .hidden
        measurement.lineLimit = 4
        editor.delegate = self
        editor.field = self
        editor.font = font
        editor.textColor = .textColor
        editor.drawsBackground = false
        editor.isRichText = false
        editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = true
        editor.setAccessibilityLabel(localized("Activation Code"))

        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = editor
        addSubview(scroll)
        addSubview(prompt)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateDraft() {
        let draft = activation.codeDraft
        if editor.string != draft {
            editor.string = draft
            editor.font = font
        }
        if measurement.attributedText?.string != draft {
            measurement.attributedText = NSAttributedString(string: draft, attributes: [.font: font])
        }
        prompt.isHidden = !draft.isEmpty
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        let label = activation.codeDraft.isEmpty ? prompt : measurement
        return max(30, label.size(forWidth: width - 2 * horizontalInset).height + 2 * verticalInset)
    }

    func focus() { window?.makeFirstResponder(editor) }

    override func layout() {
        super.layout()
        scroll.frame = bounds.insetBy(dx: horizontalInset, dy: verticalInset)
        editor.minSize = scroll.contentSize
        editor.setFrameSize(NSSize(width: scroll.contentSize.width, height: max(editor.frame.height, scroll.contentSize.height)))
        prompt.frame = scroll.frame
    }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.Chrome.well(0.06).cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : editor
    }

    func textDidChange(_ notification: Notification) {
        if activation.codeDraft != editor.string { activation.codeDraft = editor.string }
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)),
             #selector(NSResponder.insertLineBreak(_:)):
            activation.activate()
        case #selector(NSResponder.insertTab(_:)):
            window?.selectNextKeyView(editor)
        case #selector(NSResponder.insertBacktab(_:)):
            window?.selectPreviousKeyView(editor)
        default:
            return false
        }
        return true
    }
}

/// The editing viewport is an implementation detail of the expanding field.
private final class ActivationCodeScrollView: NSScrollView {
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { nil }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role || attribute == .subrole { return nil }
        return super.accessibilityAttributeValue(attribute)
    }
}

private final class ActivationCodeTextView: NSTextView {
    weak var field: NSView?

    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func isAccessibilityEnabled() -> Bool { isEditable }
    override func accessibilityFrame() -> NSRect { field?.settingsAccessibilityFrame ?? .zero }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.textField.rawValue
        case .enabled: return NSNumber(value: isEditable)
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
