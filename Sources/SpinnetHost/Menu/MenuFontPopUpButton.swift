import AppKit

/// The Menu Font picker keeps just the selected family until it opens.
final class MenuFontPopUpButton: NSPopUpButton, NSMenuDelegate {
    var onSelect: ((String) -> Void)?
    var selection: String {
        didSet { if selection != oldValue { showSelection() } }
    }
    var options: [String] {
        didSet {
            guard options != oldValue else { return }
            populated = false
            showSelection()
        }
    }
    var textScale: CGFloat = 1 {
        didSet {
            guard textScale != oldValue else { return }
            // The closed title uses the menu's font.
            let font = NSFont.systemFont(ofSize: 13 * textScale)
            self.font = font
            menu?.font = font
            synchronizeTitleAndSelectedItem()
        }
    }

    private var populated = false

    init(selection: String, options: [String]) {
        self.selection = selection
        self.options = options
        super.init(frame: .zero, pullsDown: false)
        focusRingType = .none
        isBordered = false
        font = NSFont.systemFont(ofSize: 13)
        menu?.delegate = self
        target = self
        action = #selector(choose)
        setAccessibilityLabel(localized("Menu Font"))
        showSelection()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityFrame() -> NSRect {
        guard let window, let superview else { return .zero }
        return window.convertToScreen(superview.convert(alignmentRect(forFrame: frame), to: nil))
    }

    private func showSelection() {
        if populated, itemTitles.contains(selection) {
            selectItem(withTitle: selection)
            return
        }
        populated = false
        removeAllItems()
        menu?.addItem(Self.item(for: selection))
        selectItem(at: 0)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard !populated else { return }
        populated = true
        menu.removeAllItems()
        for family in options { menu.addItem(Self.item(for: family)) }
        if !options.contains(selection) { menu.addItem(Self.item(for: selection)) }
        selectItem(withTitle: selection)
    }

    @objc private func choose() {
        guard isEnabled, let family = titleOfSelectedItem, family != selection else { return }
        selection = family
        onSelect?(family)
    }

    private static var previews: [String: NSAttributedString] = [:]

    private static func item(for family: String) -> NSMenuItem {
        let item = NSMenuItem(title: family, action: nil, keyEquivalent: "")
        item.attributedTitle = preview(family)
        return item
    }

    /// Each family's preview title, kept for the life of the process so
    /// reopening the page or the popup does not create its font again.
    private static func preview(_ family: String) -> NSAttributedString {
        // The saved System value stays the item's title; only its shown
        // name is in the interface language.
        let isSystem = family == MenuAppearanceConfiguration.MenuFont.system.rawValue
        let name = isSystem ? localized(key: family) : family
        if let cached = previews[name] { return cached }
        let font = isSystem
            ? NSFont.systemFont(ofSize: 13)
            : NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 13)
                ?? NSFont.systemFont(ofSize: 13)
        let title = NSAttributedString(string: name, attributes: [.font: font])
        previews[name] = title
        return title
    }
}
