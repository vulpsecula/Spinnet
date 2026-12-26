import AppKit
import SpinnetCore

final class ClipboardHistoryHeaderView: HostView, NSTextFieldDelegate {
    private typealias Controls = ClipboardHistoryControls
    private let box = HostView()
    private let magnifier = HostIconView(.search, size: 14, color: .secondaryLabelColor)
    let search = ClipboardHistorySearchField(string: "")
    private let spinner = ClipboardHistoryControls.smallProgress()
    private let typeLabel = Controls.label(localized("Type"), color: .labelColor)
    private let sortLabel = Controls.label(localized("Sort"), color: .labelColor)
    private let kinds = HostPopupButton(popupCell: ClipboardHistoryPopupCell(textCell: "", pullsDown: false))
    /// The App filter, on view under the search.
    let appChips = ClipboardHistoryAppChips()
    private let sort = HostPopupButton(popupCell: ClipboardHistoryPopupCell(textCell: "", pullsDown: false))
    private var browsing = ClipboardHistoryBrowsing()
    var onBrowsingChange: (ClipboardHistoryBrowsing) -> Void = { _ in }
    var onSubmit: () -> Void = {}
    var onRefresh: () -> Void = {}
    var onIgnoredApplications: () -> Void = {}
    /// Nil leaves Plugin Settings out of the More menu.
    var onPluginSettings: (() -> Void)? {
        didSet { pluginSettings.isHidden = onPluginSettings == nil }
    }

    private lazy var clear = ClipboardHistoryButton(image: LucideIcon.circleX.solid.image(size: 15),
                                                    help: localized("Clear Search")) { [weak self] in
        self?.changeBrowsing { $0.text = "" }
    }
    private lazy var reset = ClipboardHistoryButton(localized("Reset")) { [weak self] in self?.changeBrowsing { $0 = .init() } }
    private let more = ClipboardHistoryMoreMenu(frame: .zero, pullsDown: true)
    private lazy var neverCollect = HostMenuItem(localized("Never Collect From"), icon: .ban) { [weak self] in
        self?.onIgnoredApplications()
    }
    private lazy var pluginSettings = HostMenuItem(localized("Plugin Settings"), icon: .settings) { [weak self] in
        self?.onPluginSettings?()
    }

    override init() {
        super.init()
        search.isBordered = false
        search.drawsBackground = false
        search.font = .systemFont(ofSize: 13)
        search.setAccessibilityLabel(localized("Search"))
        box.layer?.cornerRadius = Self.searchHeight / 2
        updateSearchPlaceholder()
        search.delegate = self
        search.target = self
        search.action = #selector(submit)
        search.cell?.sendsActionOnEndEditing = false

        clear.isBordered = false
        clear.contentTintColor = .secondaryLabelColor
        clear.preferredSize = NSSize(width: 15, height: 15)

        more.cell = ClipboardHistoryPopupCell(textCell: "", pullsDown: true)
        more.isBordered = false
        more.focusRingType = .none
        more.bezelStyle = .rounded
        (more.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        more.setAccessibilityLabel(localized("More"))
        more.cell?.setAccessibilityLabel(localized("More"))
        more.toolTip = localized("More")
        let menu = NSMenu()
        menu.autoenablesItems = false
        let label = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        // SwiftUI draws the Menu's glyph as text in the opaque text colour,
        // rather than tinting a template image with the label colour.
        label.image = LucideIcon.circleEllipsis.image(size: 17, color: .textColor)
        menu.items = [label, HostMenuItem(localized("Refresh"), icon: .rotateCw) { [weak self] in self?.onRefresh() },
                      .separator(), neverCollect, pluginSettings]
        pluginSettings.isHidden = true
        more.menu = menu
        more.synchronizeTitleAndSelectedItem()
        for (popup, label, action) in [(kinds, typeLabel, #selector(changeKind)),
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
        appChips.onChoose = { [weak self] name in self?.changeBrowsing { $0.application = name } }

        for view in [box, magnifier, search, clear, spinner, more, typeLabel, kinds,
                     sortLabel, sort, reset, appChips] { addSubview(view) }
        update(browsing: browsing, applications: nil, busy: false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The search field is 28 high, as the pop-ups beside it (Clipboard-History board).
    private static let searchHeight: CGFloat = 28
    /// The search row: 2 above the search, 12 under it.
    private static let searchRowHeight: CGFloat = 2 + searchHeight + 12
    /// The App chips row, 8 above the list. An empty history has no App to
    /// choose and no such row.
    override var intrinsicContentSize: NSSize {
        let appRow = appChips.isHidden ? 0 : ClipboardHistoryAppChips.height + 8
        return NSSize(width: NSView.noIntrinsicMetric, height: Self.searchRowHeight + appRow)
    }

    /// `applications` is nil until the history is read; the row keeps its room.
    func update(browsing: ClipboardHistoryBrowsing, applications names: [String]?,
                bundleIDs: [String: String] = [:], busy: Bool, collects: Bool = true) {
        self.browsing = browsing
        // Off, nothing is collected from any App.
        neverCollect.isHidden = !collects
        if search.stringValue != browsing.text {
            search.stringValue = browsing.text
            (search.currentEditor() as? NSTextView)?.string = browsing.text
        }
        clear.isHidden = browsing.text.isEmpty
        reset.isHidden = browsing == ClipboardHistoryBrowsing()
        spinner.isHidden = !busy
        appChips.update(names: names ?? [], bundleIDs: bundleIDs, chosen: browsing.application)
        if appChips.isHidden != (names?.isEmpty == true) {
            appChips.isHidden.toggle()
            superview?.needsLayout = true
        }
        kinds.selectItem(at: ClipboardHistoryBrowsing.Kind.allCases.firstIndex(of: browsing.kind) ?? 0)
        sort.selectItem(at: ClipboardHistoryBrowsing.Sort.allCases.firstIndex(of: browsing.sort) ?? 0)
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
        let center: CGFloat = 2 + Self.searchHeight / 2
        let right = bounds.width - inset
        Controls.place(more, x: right - 25, centerY: center, size: NSSize(width: 25, height: HostStyle.buttonHeight))
        let popupEnd = Controls.placeTrailing([kinds, sort], edge: more.frame.minX - 4, centerY: center, spacing: 8)
        let boxEnd = popupEnd - (reset.isHidden ? 0 : reset.intrinsicContentSize.width + 8)
        box.frame = NSRect(x: inset, y: center - Self.searchHeight / 2, width: max(0, boxEnd - inset), height: Self.searchHeight)
        Controls.place(reset, x: boxEnd + 8, centerY: center)
        Controls.place(magnifier, x: inset + 12, centerY: center)
        Controls.place(clear, x: boxEnd - 24, centerY: center)
        Controls.place(spinner, x: boxEnd - (clear.isHidden ? 24 : 42), centerY: center, size: NSSize(width: 16, height: 16))
        let controlsStart = !spinner.isHidden ? spinner.frame.minX : !clear.isHidden ? clear.frame.minX : boxEnd - 8
        // The magnifier is 12 in; the text starts 4 after it (the field
        // draws its text 2 in from its own edge).
        let fieldX = inset + 12 + 14 + HostStyle.Settings.glyphGap - 2
        Controls.place(search, x: fieldX, centerY: center,
                       size: NSSize(width: max(0, controlsStart - fieldX - 2), height: 16))

        typeLabel.frame = .zero
        sortLabel.frame = .zero
        // The strip runs to the window's edge, so chips scroll out under the fade.
        appChips.frame = NSRect(x: inset, y: Self.searchRowHeight, width: max(0, bounds.width - inset),
                                height: ClipboardHistoryAppChips.height)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "r" {
            onRefresh()
            return true
        }
        return super.performKeyEquivalent(with: event)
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

    @objc private func submit() { onSubmit() }
    @objc private func changeKind() {
        guard ClipboardHistoryBrowsing.Kind.allCases.indices.contains(kinds.indexOfSelectedItem) else { return }
        changeBrowsing { $0.kind = ClipboardHistoryBrowsing.Kind.allCases[kinds.indexOfSelectedItem] }
    }
    @objc private func changeSort() {
        guard ClipboardHistoryBrowsing.Sort.allCases.indices.contains(sort.indexOfSelectedItem) else { return }
        changeBrowsing { $0.sort = ClipboardHistoryBrowsing.Sort.allCases[sort.indexOfSelectedItem] }
    }
}

final class ClipboardHistorySearchField: HostPlainTextField {
    override func accessibilityFrame() -> NSRect { super.accessibilityFrame().insetBy(dx: 1, dy: 1) }
}

private final class ClipboardHistoryMoreMenu: NSPopUpButton {
    override func draw(_ dirtyRect: NSRect) {
        let icon = LucideIcon.circleEllipsis.image(size: 17, color: .secondaryLabelColor)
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
