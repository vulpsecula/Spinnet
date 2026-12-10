import AppKit

/// Shared menu pop-up for Plugin View settings and form choice fields.
final class PluginViewPopUpButton: NSPopUpButton {
    private let onChange: (Int) -> Void
    private var spokenTitle: String

    init(spokenTitle: String, controlSize: NSControl.ControlSize, titles: [String], onChange: @escaping (Int) -> Void) {
        self.spokenTitle = spokenTitle
        self.onChange = onChange
        super.init(frame: .zero, pullsDown: false)
        let popUpCell = PluginViewPopUpCell(textCell: "", pullsDown: false)
        popUpCell.spokenTitle = spokenTitle
        cell = popUpCell
        self.controlSize = controlSize
        font = .systemFont(ofSize: NSFont.systemFontSize(for: controlSize))
        replaceItems(with: titles)
        target = self
        action = #selector(selectionChanged)
        setAccessibilityElement(true)
        setAccessibilityRole(.popUpButton)
        setAccessibilityChildren([])
        setAccessibilityLabel(spokenTitle)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(spokenTitle: String, titles: [String]) {
        self.spokenTitle = spokenTitle
        (cell as? PluginViewPopUpCell)?.spokenTitle = spokenTitle
        setAccessibilityLabel(spokenTitle)
        if itemTitles != titles { replaceItems(with: titles) }
    }

    private func replaceItems(with titles: [String]) {
        removeAllItems()
        // NSPopUpButton treats repeated titles as one item when inserting.
        // Choices have distinct values even when they have the same display title.
        addItems(withTitles: titles.indices.map { String($0) })
        for (item, title) in zip(itemArray, titles) { item.title = title }
        synchronizeTitleAndSelectedItem()
    }

    override func accessibilityLabel() -> String? { spokenTitle }
    override func accessibilityFrame() -> NSRect {
        window.map { $0.convertToScreen(convert(alignmentRect(forFrame: bounds), to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.popUpButton.rawValue
        case .description: return spokenTitle
        case .title: return nil
        case .value: return titleOfSelectedItem
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    @objc private func selectionChanged() { onChange(indexOfSelectedItem) }
}

private final class PluginViewPopUpCell: NSPopUpButtonCell {
    var spokenTitle = ""

    override func accessibilityLabel() -> String? { spokenTitle }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .description { return spokenTitle }
        return super.accessibilityAttributeValue(attribute)
    }
}
