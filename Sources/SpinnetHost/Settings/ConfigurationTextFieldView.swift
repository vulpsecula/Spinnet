import AppKit

/// The rounded system text field shared by Plugin Settings and Configuration Sheets.
class ConfigurationTextFieldView: NSTextField, NSTextFieldDelegate, PluginSheetMeasuring, HostEnvironmentReading {
    var onChange: (String) -> Void
    private let hint: String
    var spokenHelp: String?

    init(text: String, placeholder: String, onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        hint = placeholder
        super.init(frame: .zero)
        configure(text: text)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func configure(text: String) {
        isEditable = true
        isSelectable = true
        isBezeled = true
        bezelStyle = .roundedBezel
        font = .systemFont(ofSize: 13)
        lineBreakMode = .byClipping
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
        placeholderString = hint
        stringValue = text
        delegate = self
    }

    func updateText(_ text: String) {
        let editor = currentEditor() as? NSTextView
        guard editor?.hasMarkedText() != true, (editor?.string ?? stringValue) != text else { return }
        updateConfigurationFieldText(self, editor: editor, text: text)
    }

    func controlTextDidChange(_ notification: Notification) { onChange(stringValue) }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if let font {
            // The rounded bezel adds four points on each side of the native line box.
            size.height = PluginSheetTypography.textLayout.defaultLineHeight(for: font) + 8
        }
        return size
    }

    func size(forWidth width: CGFloat) -> NSSize {
        let size = intrinsicContentSize
        return NSSize(width: !width.isFinite ? size.width : width, height: size.height)
    }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        firstBaselineOffsetFromTop - (super.intrinsicContentSize.height - size(forWidth: width).height) / 2
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    func hostEnvironmentDidChange() {
        font = HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
        invalidateIntrinsicContentSize()
    }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityHelp() -> String? { spokenHelp ?? toolTip }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .help { return accessibilityHelp() }
        return super.accessibilityAttributeValue(attribute)
    }
}


/// Keep a model update visible while AppKit has a field editor installed.
func updateConfigurationFieldText(_ field: NSTextField, editor: NSTextView?, text: String) {
    let selection = editor?.selectedRange()
    field.stringValue = text
    guard let editor, editor.string != text else { return }
    editor.string = text
    if let selection {
        let length = (text as NSString).length
        let start = min(length, selection.location)
        editor.setSelectedRange(NSRange(location: start, length: min(selection.length, length - start)))
    }
}
