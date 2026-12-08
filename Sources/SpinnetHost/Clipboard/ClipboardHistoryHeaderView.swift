import AppKit
import SpinnetCore

final class ClipboardHistoryHeaderView: HostView, NSTextFieldDelegate {
    private typealias Controls = ClipboardHistoryControls
    private let box = PluginFieldBoxView()
    private let magnifier = HostIconView(.magnifyingGlass, size: 14, color: .secondaryLabelColor)
    let search = ClipboardHistorySearchField(string: "")
    private let spinner = ClipboardHistoryControls.smallProgress()
    private let typeLabel = Controls.label(localized("Type"), color: .labelColor)
    private let appLabel = Controls.label(localized("App"), color: .labelColor)
    private let sortLabel = Controls.label(localized("Sort"), color: .labelColor)
    private let kinds = ClipboardHistoryPopup()
    private let applications = ClipboardHistoryPopup()
    private let sort = ClipboardHistoryPopup()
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
    private lazy var refresh = ClipboardHistoryButton(image: PhosphorIcon.arrowsClockwise.image(size: 15),
                                                      help: localized("Refresh"), key: "r") { [weak self] in self?.onRefresh() }
    private lazy var reset = ClipboardHistoryButton(localized("Reset")) { [weak self] in self?.changeBrowsing { $0 = .init() } }
    private let more = ClipboardHistoryMoreMenu(frame: .zero, pullsDown: true)
    private lazy var clearItem = menuItem(localized("Clear History…"), action: #selector(clearHistory))

    override init() {
        super.init()
        search.isBordered = false
        search.drawsBackground = false
        search.focusRingType = .none
        search.placeholderString = localized("Search")
        search.font = .systemFont(ofSize: 13)
        search.delegate = self
        search.target = self
        search.action = #selector(submit)
        search.cell?.sendsActionOnEndEditing = false

        clear.isBordered = false
        clear.contentTintColor = .secondaryLabelColor
        clear.preferredSize = NSSize(width: 15, height: 15)
        refresh.preferredSize = NSSize(width: 39, height: 23)
        refresh.clipsToBounds = true
        reset.isBordered = false
        let linkFont = NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .small))
        reset.font = linkFont
        reset.contentTintColor = .linkColor
        reset.accessibleRole = .link
        let linkWidth = ceil((reset.title as NSString).size(withAttributes: [.font: linkFont]).width)
        reset.preferredSize = NSSize(width: linkWidth, height: 14)

        more.cell = ClipboardHistoryPopupCell(textCell: "", pullsDown: true)
        more.isBordered = false
        more.bezelStyle = .rounded
        more.toolTip = localized("More")
        let menu = NSMenu()
        menu.autoenablesItems = false
        let label = NSMenuItem(title: PhosphorIcon.dotsThreeCircle.glyph, action: nil, keyEquivalent: "")
        // SwiftUI draws the Menu's glyph as text in the opaque text colour,
        // rather than tinting a template image with the label colour.
        label.image = PhosphorIcon.dotsThreeCircle.image(size: 17, color: .textColor)
        menu.items = [label, clearItem, menuItem(localized("Ignored Applications…"), action: #selector(ignoredApplications)),
                      .separator(), menuItem(localized("Plugin Settings…"), action: #selector(pluginSettings)),
                      menuItem(localized("Privacy Settings…"), action: #selector(privacy))]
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

        for view in [box, magnifier, search, clear, spinner, refresh, more, typeLabel, kinds,
                     appLabel, applications, sortLabel, sort, reset] { addSubview(view) }
        update(browsing: browsing, applications: [], busy: false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 70) }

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

    override func layout() {
        super.layout()
        // The search row: the 30-point box under a 2-point inset.
        let center: CGFloat = 17
        let right = bounds.width - 16
        Controls.place(more, x: right - 36, centerY: center, size: NSSize(width: 36, height: 17))
        Controls.place(refresh, x: more.frame.minX - 47, centerY: center)
        Controls.place(spinner, x: refresh.frame.minX - 24, centerY: center, size: NSSize(width: 16, height: 16))
        let boxRight = (spinner.isHidden ? refresh.frame.minX : spinner.frame.minX) - 8
        box.frame = NSRect(x: 16, y: 2, width: max(0, boxRight - 16), height: 30)
        Controls.place(magnifier, x: 26, centerY: box.frame.midY)
        Controls.place(clear, x: boxRight - 25, centerY: box.frame.midY)
        let fieldRight = (clear.isHidden ? boxRight - 8 : clear.frame.minX - 2)
        Controls.place(search, x: 42, centerY: box.frame.midY,
                       size: NSSize(width: max(0, fieldRight - 42), height: 16))

        var x: CGFloat = 16
        for (label, popup) in [(typeLabel, kinds), (appLabel, applications), (sortLabel, sort)] {
            Controls.place(label, x: x, centerY: 50)
            let natural = popup.intrinsicContentSize
            // Measured: SwiftUI's App picker is a point narrower than the pop-up
            // at 1x, and as wide at 2x.
            let appAdjustment: CGFloat = popup === applications && pixelScale == 1 ? 1 : 0
            let size = NSSize(width: natural.width - appAdjustment, height: natural.height)
            Controls.place(popup, x: label.frame.maxX + 8, centerY: 50, size: size)
            x = popup.frame.maxX + 12
        }
        let resetX = min(x + 12, bounds.width - 16 - reset.intrinsicContentSize.width)
        Controls.place(reset, x: resetX, centerY: 50)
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

private final class ClipboardHistoryPopup: NSPopUpButton {
    init() {
        super.init(frame: .zero, pullsDown: false)
        cell = ClipboardHistoryPopupCell(textCell: "", pullsDown: false)
        controlSize = .small
        font = .systemFont(ofSize: NSFont.systemFontSize(for: controlSize))
        bezelStyle = .rounded
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityFrame() -> NSRect { ClipboardHistoryControls.accessibilityFrame(of: self) }
}

private final class ClipboardHistoryMoreMenu: NSPopUpButton {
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
