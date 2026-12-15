import AppKit
import SpinnetCore

final class ClipboardHistoryHeaderView: HostView, NSTextFieldDelegate {
    private typealias Controls = ClipboardHistoryControls
    private let box = HostView()
    private let magnifier = HostIconView(.magnifyingGlass, size: 14, color: .secondaryLabelColor)
    let search = ClipboardHistorySearchField(string: "")
    private let spinner = ClipboardHistoryControls.smallProgress()
    private let typeLabel = Controls.label(localized("Type"), color: .labelColor)
    private let appLabel = Controls.label(localized("App"), color: .labelColor)
    private let sortLabel = Controls.label(localized("Sort"), color: .labelColor)
    private let kinds = HostPopupButton(popupCell: ClipboardHistoryPopupCell(textCell: "", pullsDown: false))
    private let applications = HostPopupButton(popupCell: ClipboardHistoryPopupCell(textCell: "", pullsDown: false))
    private let sort = HostPopupButton(popupCell: ClipboardHistoryPopupCell(textCell: "", pullsDown: false))
    private var showsAppFilter = false
    private var applicationNames: [String] = []
    private var browsing = ClipboardHistoryBrowsing()
    var onBrowsingChange: (ClipboardHistoryBrowsing) -> Void = { _ in }
    var onSubmit: () -> Void = {}
    var onRefresh: () -> Void = {}
    var onClearHistory: () -> Void = {}
    var onIgnoredApplications: () -> Void = {}
    var onPluginSettings: () -> Void = {}
    var onPrivacy: () -> Void = {}

    private lazy var clear = ClipboardHistoryButton(image: PhosphorIcon.xCircle.weight(.fill).image(size: 15),
                                                    help: localized("Clear Search")) { [weak self] in
        self?.changeBrowsing { $0.text = "" }
    }
    private lazy var reset = ClipboardHistoryButton(localized("Reset")) { [weak self] in self?.changeBrowsing { $0 = .init() } }
    private let more = ClipboardHistoryMoreMenu(frame: .zero, pullsDown: true)
    private lazy var clearItem = menuItem(localized("Clear History…"), action: #selector(clearHistory))

    override init() {
        super.init()
        search.isBordered = false
        search.drawsBackground = false
        search.focusRingType = .none
        search.font = .systemFont(ofSize: 13)
        search.setAccessibilityLabel(localized("Search"))
        box.layer?.cornerRadius = HostStyle.buttonHeight / 2
        updateSearchPlaceholder()
        search.delegate = self
        search.target = self
        search.action = #selector(submit)
        search.cell?.sendsActionOnEndEditing = false

        clear.isBordered = false
        clear.contentTintColor = .secondaryLabelColor
        clear.preferredSize = NSSize(width: 15, height: 15)
        reset.isBordered = false
        let linkFont = NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .small))
        reset.font = linkFont
        reset.contentTintColor = .linkColor
        reset.accessibleRole = .link
        let linkWidth = ceil((reset.title as NSString).size(withAttributes: [.font: linkFont]).width)
        reset.preferredSize = NSSize(width: linkWidth, height: 14)

        more.cell = ClipboardHistoryPopupCell(textCell: "", pullsDown: true)
        more.isBordered = false
        more.focusRingType = .none
        more.bezelStyle = .rounded
        (more.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        more.setAccessibilityLabel(localized("More"))
        more.toolTip = localized("More")
        let menu = NSMenu()
        menu.autoenablesItems = false
        let label = NSMenuItem(title: PhosphorIcon.dotsThreeCircle.glyph, action: nil, keyEquivalent: "")
        // SwiftUI draws the Menu's glyph as text in the opaque text colour,
        // rather than tinting a template image with the label colour.
        label.image = PhosphorIcon.dotsThreeCircle.image(size: 17, color: .textColor)
        menu.items = [label, clearItem, menuItem(localized("Ignored Applications…"), action: #selector(ignoredApplications)),
                      .separator(), menuItem(localized("Plugin Settings…"), action: #selector(pluginSettings)),
                      menuItem(localized("Privacy Settings…"), action: #selector(privacy)),
                      .separator(), menuItem(localized("App"), action: #selector(toggleAppFilter)),
                      menuItem(localized("Refresh"), action: #selector(refreshHistory))]
        more.menu = menu
        more.synchronizeTitleAndSelectedItem()
        for (popup, label, action) in [(kinds, typeLabel, #selector(changeKind)),
                                       (applications, appLabel, #selector(changeApplication)),
                                       (sort, sortLabel, #selector(changeSort))] {
            popup.target = self
            popup.action = action
            // VoiceOver names each pop-up by its label, as SwiftUI's Picker
            // links it. Accessibility clients read a pop-up through its cell.
            popup.setAccessibilityTitleUIElement(label)
            popup.cell?.setAccessibilityTitleUIElement(label)
        }
        kinds.addItems(withTitles: ClipboardHistoryBrowsing.Kind.allCases.map(\.title))
        sort.addItems(withTitles: ClipboardHistoryBrowsing.Sort.allCases.map(\.title))
        applications.addItem(withTitle: localized("All Applications"))

        for view in [box, magnifier, search, clear, spinner, more, typeLabel, kinds,
                     appLabel, applications, sortLabel, sort, reset] { addSubview(view) }
        update(browsing: browsing, applications: [], busy: false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: showsAppFilter ? 74 : 42) }

    func update(browsing: ClipboardHistoryBrowsing, applications names: [String], busy: Bool) {
        self.browsing = browsing
        if search.stringValue != browsing.text {
            search.stringValue = browsing.text
            (search.currentEditor() as? NSTextView)?.string = browsing.text
        }
        clear.isHidden = browsing.text.isEmpty
        reset.isHidden = browsing == ClipboardHistoryBrowsing()
        spinner.isHidden = !busy
        clearItem.isEnabled = !busy
        if applicationNames != names {
            applicationNames = names
            applications.removeAllItems()
            applications.addItem(withTitle: localized("All Applications"))
            if !names.isEmpty {
                applications.menu?.addItem(.separator())
                for name in names {
                    applications.menu?.addItem(NSMenuItem(title: name, action: nil, keyEquivalent: ""))
                }
            }
        }
        kinds.selectItem(at: ClipboardHistoryBrowsing.Kind.allCases.firstIndex(of: browsing.kind) ?? 0)
        sort.selectItem(at: ClipboardHistoryBrowsing.Sort.allCases.firstIndex(of: browsing.sort) ?? 0)
        if let name = browsing.application, let index = names.firstIndex(of: name) {
            applications.selectItem(at: index + 2)
        } else {
            applications.selectItem(at: 0)
        }
        needsLayout = true
    }

    override func updateLayerColors() {
        box.layer?.backgroundColor = HostStyle.Settings.fill.cgColor
        updateSearchPlaceholder()
    }

    private func updateSearchPlaceholder() {
        search.placeholderAttributedString = NSAttributedString(
            string: localized("Search clipboard history"),
            attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor]
        )
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.panelContentInset
        let center: CGFloat = 16
        let right = bounds.width - inset
        Controls.place(more, x: right - 25, centerY: center, size: NSSize(width: 25, height: HostStyle.buttonHeight))
        let popupEnd = Controls.placeTrailing([kinds, sort], edge: more.frame.minX - 4, centerY: center, spacing: 8)
        let boxEnd = popupEnd - (reset.isHidden ? 0 : reset.intrinsicContentSize.width + 8)
        box.frame = NSRect(x: inset, y: 2, width: max(0, boxEnd - inset), height: HostStyle.buttonHeight)
        Controls.place(reset, x: boxEnd + 4, centerY: center)
        Controls.place(magnifier, x: inset + 12, centerY: center)
        Controls.place(clear, x: boxEnd - 24, centerY: center)
        Controls.place(spinner, x: boxEnd - (clear.isHidden ? 24 : 42), centerY: center, size: NSSize(width: 16, height: 16))
        let controlsStart = !spinner.isHidden ? spinner.frame.minX : !clear.isHidden ? clear.frame.minX : boxEnd - 8
        let fieldX = inset + 34
        Controls.place(search, x: fieldX, centerY: center,
                       size: NSSize(width: max(0, controlsStart - fieldX - 2), height: 16))

        typeLabel.frame = .zero
        sortLabel.frame = .zero
        appLabel.isHidden = !showsAppFilter
        applications.isHidden = !showsAppFilter
        Controls.place(appLabel, x: inset, centerY: 53)
        let appX = appLabel.frame.maxX + 8
        let appWidth = min(applications.intrinsicContentSize.width, max(0, right - appX))
        Controls.place(applications, x: appX, centerY: 53, size: NSSize(width: appWidth, height: HostStyle.buttonHeight))
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "r" {
            onRefresh()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    @objc private func refreshHistory() { onRefresh() }

    @objc private func toggleAppFilter() {
        showsAppFilter.toggle()
        invalidateIntrinsicContentSize()
        superview?.needsLayout = true
    }

    func controlTextDidChange(_ obj: Notification) { changeBrowsing { $0.text = search.stringValue } }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        onSubmit()
        return true
    }

    private func changeBrowsing(_ change: (inout ClipboardHistoryBrowsing) -> Void) {
        var value = browsing
        change(&value)
        if value != browsing { onBrowsingChange(value) }
    }

    private func menuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func submit() { onSubmit() }
    @objc private func clearHistory() { if clearItem.isEnabled { onClearHistory() } }
    @objc private func ignoredApplications() { onIgnoredApplications() }
    @objc private func pluginSettings() { onPluginSettings() }
    @objc private func privacy() { onPrivacy() }
    @objc private func changeKind() {
        guard ClipboardHistoryBrowsing.Kind.allCases.indices.contains(kinds.indexOfSelectedItem) else { return }
        changeBrowsing { $0.kind = ClipboardHistoryBrowsing.Kind.allCases[kinds.indexOfSelectedItem] }
    }
    @objc private func changeSort() {
        guard ClipboardHistoryBrowsing.Sort.allCases.indices.contains(sort.indexOfSelectedItem) else { return }
        changeBrowsing { $0.sort = ClipboardHistoryBrowsing.Sort.allCases[sort.indexOfSelectedItem] }
    }
    @objc private func changeApplication() {
        let index = applications.indexOfSelectedItem - 2
        changeBrowsing { $0.application = applicationNames.indices.contains(index) ? applicationNames[index] : nil }
    }
}

final class ClipboardHistorySearchField: NSTextField {
    override func accessibilityFrame() -> NSRect { super.accessibilityFrame().insetBy(dx: 1, dy: 1) }
}

private final class ClipboardHistoryMoreMenu: NSPopUpButton {
    override func draw(_ dirtyRect: NSRect) {
        let icon = PhosphorIcon.dotsThreeCircle.image(size: 17, color: .secondaryLabelColor)
        icon.draw(in: NSRect(x: (bounds.width - 17) / 2, y: (bounds.height - 17) / 2, width: 17, height: 17))
    }
    override func accessibilityFrame() -> NSRect { ClipboardHistoryControls.accessibilityFrame(of: self) }
}

/// AppKit exposes a pop-up through its cell. The represented menu has an
/// icon label, and the pickers announce their chosen value once.
private final class ClipboardHistoryPopupCell: NSPopUpButtonCell {
    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .title where !pullsDown: return ""
        case .value where pullsDown: return ""
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
