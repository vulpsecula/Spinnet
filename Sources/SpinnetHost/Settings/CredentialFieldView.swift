import AppKit

final class CredentialFieldView: HostView, PluginSheetMeasuring, NSTextFieldDelegate {
    private let secure = CredentialSecureTextField(frame: .zero)
    private let revealed: ConfigurationTextFieldView
    private let reveal = PluginSheetButton("", symbol: "eye", borderless: true, action: {})
    private let onChange: (String) -> Void
    private var isRevealed = false
    private var isSwitching = false
    /// The typing ended, not only moved between the hidden and shown key.
    var onCommit: () -> Void = {}
    var edgeColor: NSColor? {
        didSet {
            (secure.cell as? ConfigurationSecureFieldBoxCell)?.edgeColor = edgeColor
            revealed.edgeColor = edgeColor
            secure.needsDisplay = true
        }
    }
    var hint: String {
        get { secure.placeholderString ?? "" }
        set {
            guard newValue != hint else { return }
            secure.placeholderString = newValue
            revealed.placeholderString = newValue
        }
    }
    var fieldInUse: NSTextField { activeField }

    init(secret: String, placeholder: String?, isRevealed: Bool = false, onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        self.isRevealed = isRevealed
        let hint = placeholder ?? localized("Not set")
        revealed = ConfigurationTextFieldView(text: isRevealed ? secret : "", placeholder: hint, onChange: onChange)
        super.init()
        secure.cell = ConfigurationSecureFieldBoxCell(textCell: secret)
        secure.isEditable = true
        secure.isSelectable = true
        secure.isBezeled = false
        secure.isBordered = false
        secure.drawsBackground = false
        secure.focusRingType = .none
        secure.cell?.usesSingleLineMode = true
        secure.cell?.isScrollable = true
        secure.font = .systemFont(ofSize: 13)
        secure.placeholderString = hint
        secure.stringValue = secret
        secure.delegate = self
        revealed.isHidden = true
        for child in [secure, revealed, reveal] { addSubview(child) }
        // The Plugin Settings board keeps Show inside the field, at its end.
        (secure.cell as? ConfigurationSecureFieldBoxCell)?.trailingInset = Self.revealRoom
        (revealed.cell as? ConfigurationFieldBoxCell)?.trailingInset = Self.revealRoom
        reveal.run = { [weak self] in self?.toggleVisibility() }
        revealed.onCommit = { [weak self] in self?.commit() }
        let help = localized("Spinnet keeps this key in your Keychain and adds it to requests itself; the Plugin never reads it.")
        toolTip = help
        secure.toolTip = help
        revealed.spokenHelp = help
        reveal.spokenHelp = help
        updateReveal()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var activeField: NSTextField { isRevealed ? revealed : secure }

    func updateSecret(_ value: String) {
        if isRevealed {
            revealed.updateText(value)
        } else {
            let editor = secure.currentEditor() as? NSTextView
            guard editor?.hasMarkedText() != true, (editor?.string ?? secure.stringValue) != value else { return }
            updateConfigurationFieldText(secure, editor: editor, text: value)
        }
    }

    func controlTextDidChange(_ notification: Notification) { onChange(secure.stringValue) }
    func controlTextDidEndEditing(_ notification: Notification) { commit() }
    private func commit() { if !isSwitching { onCommit() } }

    /// Show's room inside the box: its width and a 4-point gap from the text.
    static let revealRoom: CGFloat = 20

    func size(forWidth width: CGFloat) -> NSSize {
        let height = max(activeField.intrinsicContentSize.height, reveal.intrinsicContentSize.height)
        return NSSize(width: !width.isFinite ? 150 : width, height: height)
    }

    override var intrinsicContentSize: NSSize { size(forWidth: .infinity) }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        // Both fields draw the same box and font; the plain one measures
        // its baseline inside the box.
        revealed.font = secure.font
        return revealed.firstBaseline(forWidth: width) + (size(forWidth: width).height - revealed.size(forWidth: width).height) / 2
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        secure.font = HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        let size = reveal.intrinsicContentSize
        let height = activeField.intrinsicContentSize.height
        activeField.frame = NSRect(x: 0, y: pixelRounded((bounds.height - height) / 2, .toNearestOrEven),
                                   width: bounds.width, height: height)
        // Show sits inside the box, as far from its end as the text is from its start's edge.
        reveal.frame = NSRect(x: bounds.width - size.width - (ConfigurationFieldBox.textInset - 4),
                              y: pixelRounded((bounds.height - size.height) / 2, .toNearestOrEven),
                              width: size.width, height: size.height)
    }

    private func toggleVisibility() {
        let previous = activeField
        let editor = previous.currentEditor() as? NSTextView
        let value = editor?.string ?? previous.stringValue
        let wasEditing = editor != nil
        isSwitching = true
        defer { isSwitching = false }
        isRevealed.toggle()
        activeField.stringValue = value
        updateReveal()
        if wasEditing { window?.makeFirstResponder(activeField) }
        // Avoid keeping the revealed copy after it is hidden.
        if !isRevealed { revealed.stringValue = "" }
    }

    private func updateReveal() {
        secure.isHidden = isRevealed
        revealed.isHidden = !isRevealed
        reveal.setSymbol(isRevealed ? "eye.slash" : "eye")
        reveal.toolTip = isRevealed ? localized("Hide") : localized("Show")
        reveal.nameForAccessibility(isRevealed ? localized("Hide the key") : localized("Show the key"))
        needsLayout = true
    }
}


private final class CredentialSecureTextField: NSSecureTextField {
    override func becomeFirstResponder() -> Bool {
        ringAmongSeveralFields()
        return super.becomeFirstResponder()
    }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if let font { size.height = ConfigurationFieldBox.height(for: font) }
        return size
    }
}
