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
    private let keys = KeyboardShortcutEditorView.manualKeys

    static var manualKeys: [ManualShortcutKey] { [
        ManualShortcutKey(title: "A", keyCode: UInt16(kVK_ANSI_A)),
        ManualShortcutKey(title: "B", keyCode: UInt16(kVK_ANSI_B)),
        ManualShortcutKey(title: "C", keyCode: UInt16(kVK_ANSI_C)),
        ManualShortcutKey(title: "D", keyCode: UInt16(kVK_ANSI_D)),
        ManualShortcutKey(title: "E", keyCode: UInt16(kVK_ANSI_E)),
        ManualShortcutKey(title: "F", keyCode: UInt16(kVK_ANSI_F)),
        ManualShortcutKey(title: "G", keyCode: UInt16(kVK_ANSI_G)),
        ManualShortcutKey(title: "H", keyCode: UInt16(kVK_ANSI_H)),
        ManualShortcutKey(title: "I", keyCode: UInt16(kVK_ANSI_I)),
        ManualShortcutKey(title: "J", keyCode: UInt16(kVK_ANSI_J)),
        ManualShortcutKey(title: "K", keyCode: UInt16(kVK_ANSI_K)),
        ManualShortcutKey(title: "L", keyCode: UInt16(kVK_ANSI_L)),
        ManualShortcutKey(title: "M", keyCode: UInt16(kVK_ANSI_M)),
        ManualShortcutKey(title: "N", keyCode: UInt16(kVK_ANSI_N)),
        ManualShortcutKey(title: "O", keyCode: UInt16(kVK_ANSI_O)),
        ManualShortcutKey(title: "P", keyCode: UInt16(kVK_ANSI_P)),
        ManualShortcutKey(title: "Q", keyCode: UInt16(kVK_ANSI_Q)),
        ManualShortcutKey(title: "R", keyCode: UInt16(kVK_ANSI_R)),
        ManualShortcutKey(title: "S", keyCode: UInt16(kVK_ANSI_S)),
        ManualShortcutKey(title: "T", keyCode: UInt16(kVK_ANSI_T)),
        ManualShortcutKey(title: "U", keyCode: UInt16(kVK_ANSI_U)),
        ManualShortcutKey(title: "V", keyCode: UInt16(kVK_ANSI_V)),
        ManualShortcutKey(title: "W", keyCode: UInt16(kVK_ANSI_W)),
        ManualShortcutKey(title: "X", keyCode: UInt16(kVK_ANSI_X)),
        ManualShortcutKey(title: "Y", keyCode: UInt16(kVK_ANSI_Y)),
        ManualShortcutKey(title: "Z", keyCode: UInt16(kVK_ANSI_Z)),
        ManualShortcutKey(title: "0", keyCode: UInt16(kVK_ANSI_0)),
        ManualShortcutKey(title: "1", keyCode: UInt16(kVK_ANSI_1)),
        ManualShortcutKey(title: "2", keyCode: UInt16(kVK_ANSI_2)),
        ManualShortcutKey(title: "3", keyCode: UInt16(kVK_ANSI_3)),
        ManualShortcutKey(title: "4", keyCode: UInt16(kVK_ANSI_4)),
        ManualShortcutKey(title: "5", keyCode: UInt16(kVK_ANSI_5)),
        ManualShortcutKey(title: "6", keyCode: UInt16(kVK_ANSI_6)),
        ManualShortcutKey(title: "7", keyCode: UInt16(kVK_ANSI_7)),
        ManualShortcutKey(title: "8", keyCode: UInt16(kVK_ANSI_8)),
        ManualShortcutKey(title: "9", keyCode: UInt16(kVK_ANSI_9)),
        ManualShortcutKey(title: "-", keyCode: UInt16(kVK_ANSI_Minus)),
        ManualShortcutKey(title: "=", keyCode: UInt16(kVK_ANSI_Equal)),
        ManualShortcutKey(title: "[", keyCode: UInt16(kVK_ANSI_LeftBracket)),
        ManualShortcutKey(title: "]", keyCode: UInt16(kVK_ANSI_RightBracket)),
        ManualShortcutKey(title: "\\", keyCode: UInt16(kVK_ANSI_Backslash)),
        ManualShortcutKey(title: ";", keyCode: UInt16(kVK_ANSI_Semicolon)),
        ManualShortcutKey(title: "'", keyCode: UInt16(kVK_ANSI_Quote)),
        ManualShortcutKey(title: ",", keyCode: UInt16(kVK_ANSI_Comma)),
        ManualShortcutKey(title: ".", keyCode: UInt16(kVK_ANSI_Period)),
        ManualShortcutKey(title: "/", keyCode: UInt16(kVK_ANSI_Slash)),
        ManualShortcutKey(title: "`", keyCode: UInt16(kVK_ANSI_Grave)),
        ManualShortcutKey(title: localized("Return"), keyCode: UInt16(kVK_Return)),
        ManualShortcutKey(title: localized("Escape"), keyCode: UInt16(kVK_Escape)),
        ManualShortcutKey(title: localized("Tab"), keyCode: UInt16(kVK_Tab)),
        ManualShortcutKey(title: localized("Space"), keyCode: UInt16(kVK_Space)),
        ManualShortcutKey(title: localized("Delete"), keyCode: UInt16(kVK_Delete)),
        ManualShortcutKey(title: localized("Forward Delete"), keyCode: UInt16(kVK_ForwardDelete)),
        ManualShortcutKey(title: localized("Left"), keyCode: UInt16(kVK_LeftArrow)),
        ManualShortcutKey(title: localized("Right"), keyCode: UInt16(kVK_RightArrow)),
        ManualShortcutKey(title: localized("Up"), keyCode: UInt16(kVK_UpArrow)),
        ManualShortcutKey(title: localized("Down"), keyCode: UInt16(kVK_DownArrow)),
        ManualShortcutKey(title: localized("Home"), keyCode: UInt16(kVK_Home)),
        ManualShortcutKey(title: localized("End"), keyCode: UInt16(kVK_End)),
        ManualShortcutKey(title: localized("Page Up"), keyCode: UInt16(kVK_PageUp)),
        ManualShortcutKey(title: localized("Page Down"), keyCode: UInt16(kVK_PageDown)),
        ManualShortcutKey(title: localized("Help"), keyCode: UInt16(kVK_Help)),
        ManualShortcutKey(title: "F1", keyCode: UInt16(kVK_F1)),
        ManualShortcutKey(title: "F2", keyCode: UInt16(kVK_F2)),
        ManualShortcutKey(title: "F3", keyCode: UInt16(kVK_F3)),
        ManualShortcutKey(title: "F4", keyCode: UInt16(kVK_F4)),
        ManualShortcutKey(title: "F5", keyCode: UInt16(kVK_F5)),
        ManualShortcutKey(title: "F6", keyCode: UInt16(kVK_F6)),
        ManualShortcutKey(title: "F7", keyCode: UInt16(kVK_F7)),
        ManualShortcutKey(title: "F8", keyCode: UInt16(kVK_F8)),
        ManualShortcutKey(title: "F9", keyCode: UInt16(kVK_F9)),
        ManualShortcutKey(title: "F10", keyCode: UInt16(kVK_F10)),
        ManualShortcutKey(title: "F11", keyCode: UInt16(kVK_F11)),
        ManualShortcutKey(title: "F12", keyCode: UInt16(kVK_F12)),
        ManualShortcutKey(title: "F13", keyCode: UInt16(kVK_F13)),
        ManualShortcutKey(title: "F14", keyCode: UInt16(kVK_F14)),
        ManualShortcutKey(title: "F15", keyCode: UInt16(kVK_F15)),
        ManualShortcutKey(title: "F16", keyCode: UInt16(kVK_F16)),
        ManualShortcutKey(title: "F17", keyCode: UInt16(kVK_F17)),
        ManualShortcutKey(title: "F18", keyCode: UInt16(kVK_F18)),
        ManualShortcutKey(title: "F19", keyCode: UInt16(kVK_F19)),
        ManualShortcutKey(title: "F20", keyCode: UInt16(kVK_F20))
    ] }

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
        super.init([PluginSheetRow([recorder, manualButton]), columns, instructions, error], spacing: HostStyle.Settings.Space.s2)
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
            super.init([(modifiers, .fixed(108)), (keys, .fixed(150))], spacing: HostStyle.Settings.Space.s4)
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
