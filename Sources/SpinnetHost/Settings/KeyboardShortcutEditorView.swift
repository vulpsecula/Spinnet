import AppKit
import Carbon

final class KeyboardShortcutEditorView: PluginSheetStack {
    let recorder = KeyboardShortcutCaptureView()
    private let manualButton: SlotShortcutLink
    private let modifiers: [ManualShortcutModifier: SmallModifierCheckBox]
    private let keyPicker: PluginSheetPopUp
    private let setButton: PluginSheetButton
    private let columns: PluginSheetRow
    private let instructions: PluginSheetRow
    private let error = PluginSheetParagraph("", typography: .caption, color: .systemRed)
    private let onChange: (MenuKeyboardShortcut?) -> Void
    private let accessibilityLabelOverride: String?
    private var shortcut: MenuKeyboardShortcut?
    private var manualEntryVisible: Bool
    private var manualModifiers: Set<ManualShortcutModifier> = []
    private var manualKeyCode = UInt16(kVK_ANSI_A)
    private var manualError: String?
    private let keys = KeyboardShortcutEditor.manualKeys

    init(shortcut: MenuKeyboardShortcut?, startsWithManualChooser: Bool = false, initialError: String? = nil,
         accessibilityLabelOverride: String? = nil, onChange: @escaping (MenuKeyboardShortcut?) -> Void) {
        self.shortcut = shortcut
        self.onChange = onChange
        self.accessibilityLabelOverride = accessibilityLabelOverride
        manualEntryVisible = startsWithManualChooser
        manualError = initialError
        manualButton = SlotShortcutLink()
        let modifierBoxes = Dictionary(uniqueKeysWithValues: ManualShortcutModifier.allCases.map {
            let box = SmallModifierCheckBox($0.title)
            return ($0, box)
        })
        modifiers = modifierBoxes
        let keyLabel = Self.captionHeading(localized("Key"))
        keyPicker = PluginSheetPopUp(titles: keys.map(\.title), label: keyLabel)
        setButton = PluginSheetButton(localized("Set Shortcut"), size: .small, action: {})
        let modifierColumn = PluginSheetStack([Self.captionHeading(localized("Modifiers"))]
            + ManualShortcutModifier.allCases.compactMap { modifierBoxes[$0] }, spacing: 4)
        let keyColumn = PluginSheetStack([keyLabel, keyPicker], spacing: 4)
        columns = SlotShortcutColumns(modifiers: modifierColumn, keys: keyColumn)
        instructions = PluginSheetRow([setButton,
            pluginSheetLabel(localized("Choose one or more modifiers and a key."), .caption, color: .secondaryLabelColor)])
        super.init([PluginSheetRow([recorder, manualButton]), columns, instructions, error], spacing: 6)
        manualButton.run = { [weak self] in self?.toggleManualChooser() }
        setButton.run = { [weak self] in self?.applyManualSelection() }
        for (modifier, box) in modifiers {
            box.onChange = { [weak self] in self?.setModifier(modifier, selected: $0) }
        }
        keyPicker.onChange = { [weak self] index in
            guard let self, self.keys.indices.contains(index) else { return }
            self.manualKeyCode = self.keys[index].keyCode
        }
        syncManualSelection()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(shortcut: MenuKeyboardShortcut?) {
        guard self.shortcut != shortcut else { return }
        self.shortcut = shortcut
        syncManualSelection()
        refresh()
    }

    private func changeShortcut(_ shortcut: MenuKeyboardShortcut?) {
        update(shortcut: shortcut)
        onChange(shortcut)
    }

    private func toggleManualChooser() {
        manualEntryVisible.toggle()
        if manualEntryVisible {
            syncManualSelection()
            manualError = nil
        }
        refresh()
        window?.recalculateKeyViewLoop()
    }

    private func setModifier(_ modifier: ManualShortcutModifier, selected: Bool) {
        if selected { manualModifiers.insert(modifier) }
        else { manualModifiers.remove(modifier) }
        manualError = nil
        refresh()
    }

    private func syncManualSelection() {
        guard let shortcut else {
            manualModifiers = []
            return
        }
        manualModifiers = Set(ManualShortcutModifier.allCases.filter { shortcut.modifiers & $0.carbonValue != 0 })
        if let key = keys.first(where: { UInt32($0.keyCode) == shortcut.keyCode }) { manualKeyCode = key.keyCode }
    }

    private func applyManualSelection() {
        if manualModifiers.isEmpty {
            manualError = localized("Choose at least one modifier.")
        } else if let key = keys.first(where: { $0.keyCode == manualKeyCode }) {
            let symbols = ManualShortcutModifier.allCases.filter { manualModifiers.contains($0) }.map(\.symbol).joined()
            if let parsed = MenuKeyboardShortcut(manualText: symbols + key.title) {
                manualError = nil
                changeShortcut(parsed)
            } else {
                manualError = localized("This key combination is not supported.")
            }
        } else {
            manualError = localized("Choose a key.")
        }
        refresh()
    }

    private func refresh() {
        recorder.configure(shortcut: shortcut) { [weak self] in self?.changeShortcut($0) }
        if let accessibilityLabelOverride {
            recorder.setAccessibilityLabel(accessibilityLabelOverride)
        }
        manualButton.title = manualEntryVisible ? localized("Hide Manual Chooser") : localized("Choose Manually…")
        manualButton.nameForAccessibility(accessibilityLabelOverride
                                          ?? (manualEntryVisible ? localized("Hide manual keyboard shortcut chooser")
                                              : localized("Choose keyboard shortcut manually")))
        columns.isHidden = !manualEntryVisible
        instructions.isHidden = !manualEntryVisible
        error.isHidden = !manualEntryVisible || manualError == nil
        error.text = manualError ?? ""
        for (modifier, box) in modifiers { box.state = manualModifiers.contains(modifier) ? .on : .off }
        keyPicker.selectItem(at: keys.firstIndex { $0.keyCode == manualKeyCode } ?? -1)
        setButton.isEnabled = !manualModifiers.isEmpty
        invalidateSheetLayout()
    }

    private static func captionHeading(_ text: String) -> HostLabel {
        let label = HostLabel(text)
        label.attributedText = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 10, weight: .semibold)])
        return label
    }

    private final class SlotShortcutColumns: PluginSheetRow {
        private let modifierColumn: PluginSheetStack
        private let keyColumn: PluginSheetStack

        init(modifiers: PluginSheetStack, keys: PluginSheetStack) {
            modifierColumn = modifiers
            keyColumn = keys
            super.init([(modifiers, .fixed(108)), (keys, .fixed(150))], spacing: 18)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func layout() {
            super.layout()
            modifierColumn.frame.origin.y = 0
            keyColumn.frame.origin.y = 0
        }
    }
}

private final class SlotShortcutLink: NSButton, PluginSheetMeasuring, HostEnvironmentReading {
    var run: () -> Void = {}
    private var spokenTitle: String?
    private let label = HostLabel(color: .linkColor)

    init() {
        super.init(frame: .zero)
        installSettingsCell(title: "", action: #selector(invoke)) { [weak self] in self?.updateColor() }
        label.accessibilityKind = .hidden
        label.alignment = .center
        addSubview(label)
        setAccessibilityRole(.link)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }

    override var title: String {
        didSet {
            label.text = title
            invalidateIntrinsicContentSize()
        }
    }

    func nameForAccessibility(_ name: String) {
        spokenTitle = name
        setAccessibilityLabel(name)
        cell?.setAccessibilityLabel(name)
    }

    override var intrinsicContentSize: NSSize { label.size(forWidth: .infinity) }

    func size(forWidth width: CGFloat) -> NSSize { label.size(forWidth: width) }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat { label.firstBaseline(forWidth: width) }

    override func layout() {
        super.layout()
        label.frame = bounds
    }

    func hostEnvironmentDidChange() {
        invalidateIntrinsicContentSize()
    }

    private func updateColor() {
        label.textColor = HostStyle.faded(.linkColor, isEnabled ? (isHighlighted ? 0.7 : 1) : 0.45)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func accessibilityRole() -> NSAccessibility.Role? { .link }
    override func accessibilityLabel() -> String? { spokenTitle ?? title }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.link.rawValue
        case .description: return accessibilityLabel()
        case .title, .value: return nil
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    @objc private func invoke() {
        guard isEnabled else { return }
        run()
    }
}

private final class SmallModifierCheckBox: NSButton, PluginSheetMeasuring, HostEnvironmentReading {
    var onChange: (Bool) -> Void = { _ in }

    init(_ title: String) {
        super.init(frame: .zero)
        setButtonType(.switch)
        controlSize = .small
        self.title = title
        font = .systemFont(ofSize: 13)
        target = self
        action = #selector(toggled)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// A small checkbox measures what SwiftUI's small checkbox Toggle does at
    /// every backing scale (16 pt for 13 pt text, 24 pt at 150%).
    func size(forWidth width: CGFloat) -> NSSize {
        let size = intrinsicContentSize
        return NSSize(width: min(width, size.width), height: size.height)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    func hostEnvironmentDidChange() {
        font = HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
        invalidateIntrinsicContentSize()
    }

    override func accessibilityFrame() -> NSRect {
        let size = size(forWidth: bounds.width)
        let rect = NSRect(x: 0, y: 0, width: size.width - 1, height: size.height)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    @objc private func toggled() { onChange(state == .on) }
}
