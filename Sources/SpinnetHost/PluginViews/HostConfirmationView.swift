import AppKit
import SpinnetCore

/// A Host Confirmation over a dimmed Plugin View page. The sheet follows
/// the panel's size and keeps the buttons reachable in short panels.
final class HostConfirmationOverlayView: HostView {
    private let glass = HostGlassContainer(glass: .sheet)
    private let sheet: HostConfirmationSheetView
    private let preferredWidth: CGFloat

    init(confirmation: HostConfirmation, requester: HostConfirmationRequester?,
         respond: @escaping (HostConfirmationAnswer) -> Void) {
        preferredWidth = confirmation.details == nil ? 372 : 620
        sheet = HostConfirmationSheetView(confirmation: confirmation, requester: requester,
                                          width: preferredWidth, maximumHeight: 240, embedded: true, respond: respond)
        super.init()
        setAccessibilityElement(false)
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.3).cgColor
        addSubview(glass)
        glass.contentView.addSubview(sheet)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        sheet.width = max(0, min(preferredWidth, bounds.width - 24))
        sheet.maximumHeight = max(240, bounds.height - 24)
        let height = max(sheet.minimumHeight, min(sheet.fittingSize.height, bounds.height - 24))
        let x = pixelRounded((bounds.width - sheet.width) / 2)
        let y = pixelRounded(max(12, (bounds.height - height) / 2))
        glass.frame = NSRect(x: x, y: y, width: sheet.width, height: height)
        sheet.frame = NSRect(origin: .zero, size: glass.frame.size)
    }
}

/// The embedded and floating forms of the Host's confirmation sheet.
final class HostConfirmationSheetView: HostView {
    var width: CGFloat { didSet { if width != oldValue { invalidateSize() } } }
    var maximumHeight: CGFloat { didSet { if maximumHeight != oldValue { invalidateSize() } } }

    private let provenance: ConfirmationProvenanceView
    private let disclosure: ConfirmationDisclosureView
    private let disclosureScroll = ConfirmationScrollView()
    private let disclosureDocument = HostView()
    private let cancel: NSButton
    private let confirm: NSButton
    private let embedded: Bool

    init(confirmation: HostConfirmation, requester: HostConfirmationRequester?,
         width: CGFloat, maximumHeight: CGFloat, embedded: Bool,
         respond: @escaping (HostConfirmationAnswer) -> Void) {
        self.width = width
        self.maximumHeight = maximumHeight
        self.embedded = embedded
        provenance = ConfirmationProvenanceView(requester: requester)
        disclosure = ConfirmationDisclosureView(confirmation: confirmation)
        if embedded {
            cancel = ConfirmationKeyButton(title: localized("Cancel"), isDefault: true) { respond(.declined) }
            confirm = ConfirmationKeyButton(title: confirmation.localizedConfirmTitle,
                                            isDestructive: confirmation.isDestructive) { respond(.confirmed) }
        } else {
            let button = HostCapsuleButton(title: localized("Cancel"), role: .accent, height: 32, fillsWidth: true) {
                respond(.declined)
            }
            button.shortcut = .defaultAction
            cancel = button
            confirm = HostCapsuleButton(title: confirmation.localizedConfirmTitle,
                                        role: confirmation.isDestructive ? .destructive : .quiet,
                                        height: 32, fillsWidth: true) { respond(.confirmed) }
        }
        super.init()
        // The SwiftUI confirmation uses fixed-size Host fonts throughout.
        updateHostEnvironment { $0.textScale = 1 }
        setAccessibilityElement(false)
        addSubview(provenance)
        addSubview(disclosure)
        addSubview(cancel)
        addSubview(confirm)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var buttonHeight: CGFloat { embedded ? 24 : 32 }
    private var innerWidth: CGFloat { max(0, width - 48) }
    private var provenanceHeight: CGFloat { provenance.intrinsicContentSize.height }
    var minimumHeight: CGFloat { 44 + provenanceHeight + 28 + buttonHeight }

    override var fittingSize: NSSize {
        NSSize(width: width, height: minimumHeight + disclosure.height(at: innerWidth, maximumHeight: maximumHeight))
    }

    override var intrinsicContentSize: NSSize { fittingSize }

    private func invalidateSize() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let inner = min(innerWidth, max(0, bounds.width - 48))
        provenance.frame = NSRect(x: 24, y: 22, width: min(inner, provenance.intrinsicContentSize.width),
                                  height: provenanceHeight)

        let buttonY = bounds.height - 22 - buttonHeight
        let half = max(0, (inner - 10) / 2)
        cancel.frame = NSRect(x: 24, y: buttonY, width: half, height: buttonHeight)
        confirm.frame = NSRect(x: 34 + half, y: buttonY, width: half, height: buttonHeight)

        let y = provenance.frame.maxY + 14
        let height = disclosure.height(at: inner, maximumHeight: maximumHeight)
        let available = max(0, buttonY - 14 - y)
        if embedded && height > available {
            layoutScrollingDisclosure(width: inner, height: height, top: y, available: available)
        } else {
            if disclosure.superview !== self {
                disclosure.removeFromSuperview()
                disclosureScroll.removeFromSuperview()
                addSubview(disclosure, positioned: .below, relativeTo: cancel)
            }
            disclosure.frame = NSRect(x: 24, y: y, width: inner, height: height)
        }
    }

    private func layoutScrollingDisclosure(width: CGFloat, height: CGFloat, top: CGFloat, available: CGFloat) {
        if disclosure.superview === self {
            disclosure.removeFromSuperview()
            disclosureDocument.addSubview(disclosure)
            disclosureScroll.documentView = disclosureDocument
            addSubview(disclosureScroll, positioned: .below, relativeTo: cancel)
        }
        // At the embedded sheet's minimum height, SwiftUI leaves the disclosure
        // between two 14-point gaps with a zero-height viewport. Use those gaps
        // for scrolling and start with the same blank area above the buttons.
        let topPadding: CGFloat = available == 0 ? 28 : 0
        let viewport = available + topPadding
        disclosureScroll.frame = NSRect(x: 24, y: top - topPadding / 2, width: width, height: viewport)
        disclosureDocument.frame = NSRect(x: 0, y: 0, width: width, height: height + topPadding)
        disclosure.frame = NSRect(x: 0, y: topPadding, width: width, height: height)
    }
}

private final class ConfirmationProvenanceView: HostView {
    private let parts: [NSView]
    private let value: String

    init(requester: HostConfirmationRequester?) {
        let shield = MenuItemIconImageView(icon: MenuItemIcon(symbolName: "checkmark.shield.fill"), side: 18,
                                           symbolPointSize: HostStyle.TextStyle.secondary.size, tint: .secondaryLabelColor)
        let asks = localized("Spinnet asks")
        let name = HostLabel(asks, style: HostTextStyle(size: 12, weight: .semibold))
        if let requester {
            let requestedBy = localized("Requested by")
            let icon = MenuItemIconImageView(icon: requester.icon, side: 18,
                                             symbolPointSize: HostStyle.TextStyle.secondary.size, tint: .controlAccentColor)
            parts = [shield, name, Self.secondary("·"), Self.secondary(requestedBy), icon, Self.secondary(requester.name)]
            value = [asks, "·", requestedBy, requester.name].joined(separator: ", ")
        } else {
            parts = [shield, name]
            value = asks
        }
        super.init()
        for part in parts {
            if let label = part as? HostLabel {
                label.lineLimit = 1
                label.accessibilityKind = .hidden
            }
            addSubview(part)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(value)
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityFrame() -> NSRect {
        let frame = settingsAccessibilityFrame
        return NSRect(x: frame.minX + 1, y: frame.minY, width: max(0, frame.width - 1), height: frame.height)
    }

    override var intrinsicContentSize: NSSize {
        let sizes = parts.map(\.intrinsicContentSize)
        return NSSize(width: sizes.reduce(0) { $0 + $1.width } + CGFloat(parts.count - 1) * 8,
                      height: sizes.map(\.height).max() ?? 0)
    }

    override func layout() {
        super.layout()
        var x: CGFloat = 0
        for part in parts {
            let size = part.intrinsicContentSize
            let width = max(0, min(size.width, bounds.width - x))
            part.frame = NSRect(x: x, y: (bounds.height - size.height) / 2, width: width, height: size.height)
            x += width + 8
        }
    }

    private static func secondary(_ text: String) -> HostLabel {
        HostLabel(text, style: HostStyle.TextStyle.secondary, color: .secondaryLabelColor)
    }
}

private final class ConfirmationDisclosureView: HostView {
    private let title: HostLabel
    private let details: HostConfirmationDetailsView?
    private let message: HostLabel
    private let messageScroll = ConfirmationScrollView()
    private var maximumHeight: CGFloat = 240

    init(confirmation: HostConfirmation) {
        title = HostLabel(confirmation.localizedTitle, style: HostStyle.TextStyle.sheetTitle)
        details = confirmation.details.map(HostConfirmationDetailsView.init)
        message = HostLabel(confirmation.localizedMessage, style: HostStyle.TextStyle.body)
        super.init()
        addSubview(title)
        if let details { addSubview(details) }
        message.isSelectable = true
        let document = HostView()
        document.addSubview(message)
        messageScroll.documentView = document
        addSubview(messageScroll)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func height(at width: CGFloat, maximumHeight: CGFloat) -> CGFloat {
        if self.maximumHeight != maximumHeight {
            self.maximumHeight = maximumHeight
            needsLayout = true
        }
        let detailsHeight = details.map { $0.height(at: width, height: max(100, maximumHeight - 270)) + 12 } ?? 0
        return title.size(forWidth: width).height + 12 + detailsHeight + messageHeight
    }

    private var messageHeight: CGFloat {
        min(details == nil ? maximumHeight - 160 : 100, max(36, CGFloat(message.text.count / 46 + 1) * 19))
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        title.frame = NSRect(origin: .zero, size: title.size(forWidth: width))
        var y = title.frame.maxY + 12
        if let details {
            let height = details.height(at: width, height: max(100, maximumHeight - 270))
            details.frame = NSRect(x: 0, y: y, width: width, height: height)
            y += height + 12
        }
        messageScroll.frame = NSRect(x: 0, y: y, width: width, height: max(0, messageHeight))
        message.frame = NSRect(origin: .zero, size: message.size(forWidth: width))
        messageScroll.documentView?.frame = NSRect(x: 0, y: 0, width: width, height: message.frame.height)
    }
}

private final class ConfirmationScrollView: NSScrollView {
    init() {
        super.init(frame: .zero)
        borderType = .noBorder
        drawsBackground = false
        hasVerticalScroller = true
        scrollerStyle = .overlay
        autohidesScrollers = true
        automaticallyAdjustsContentInsets = false
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}

private final class ConfirmationKeyButton: NSButton {
    private let onPress: () -> Void

    init(title: String, isDefault: Bool = false, isDestructive: Bool = false, action: @escaping () -> Void) {
        onPress = action
        super.init(frame: .zero)
        self.title = title
        target = self
        self.action = #selector(press)
        bezelStyle = .push
        controlSize = .large
        hasDestructiveAction = isDestructive
        if isDefault { keyEquivalent = "\r" }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @objc private func press() { onPress() }
}

/// The validated targets, with independent pages for actions and verification.
final class HostConfirmationDetailsView: HostView, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private static let callout = HostTextStyle(size: 12)
    private let title: HostLabel
    private let list = ConfirmationScrollView()
    private let outline = NSOutlineView()
    private let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("confirmation"))
    private let summary: Item
    private let verification: Item?
    private let actions: Page
    private let evidence: Page
    private var listHeight: CGFloat = 70
    // AppKit requests row heights as the outline data is first installed.
    private var measuredWidth: CGFloat = 536

    init(details: HostConfirmationDetails) {
        title = HostLabel(details.localizedTitle, style: HostTextStyle(size: 13, weight: .bold))
        summary = Item(.summary(details.localizedSummary))
        actions = Page(rows: details.actionRows)
        evidence = Page(rows: details.verificationRows)
        verification = details.verificationRows.isEmpty ? nil
            : Item(.verification(localized("Verification Details (\(details.verificationRows.count))")))
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(details.localizedTitle)
        addSubview(title)

        outline.style = .inset
        outline.headerView = nil
        outline.intercellSpacing = NSSize(width: 17, height: 0)
        outline.rowHeight = 24
        outline.selectionHighlightStyle = .none
        outline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        column.minWidth = 0
        outline.addTableColumn(column)
        if verification != nil {
            outline.outlineTableColumn = column
        } else {
            outline.indentationPerLevel = 0
        }
        outline.gridStyleMask = .solidHorizontalGridLineMask
        outline.dataSource = self
        outline.delegate = self
        list.drawsBackground = true
        list.backgroundColor = .controlBackgroundColor
        list.documentView = outline
        addSubview(list)

        actions.updateItems { [weak self] page in self?.changePage(ofVerification: false, to: page) }
        evidence.updateItems { [weak self] page in self?.changePage(ofVerification: true, to: page) }
        outline.reloadData()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        attribute == .role ? accessibilityRole()?.rawValue : super.accessibilityAttributeValue(attribute)
    }

    func height(at width: CGFloat, height: CGFloat) -> CGFloat {
        let height = max(60, height - 30)
        if listHeight != height {
            listHeight = height
            needsLayout = true
        }
        return title.size(forWidth: width).height + 8 + height
    }

    override func layout() {
        super.layout()
        title.frame = NSRect(origin: .zero, size: title.size(forWidth: bounds.width))
        list.frame = NSRect(x: 0, y: title.frame.maxY + 8, width: bounds.width, height: listHeight)
        let width = max(0, list.contentSize.width - 32)
        if measuredWidth != width {
            measuredWidth = width
            column.width = width
            outline.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outline.numberOfRows))
        }
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item != nil { return item as? Item === verification ? evidence.items.count : 0 }
        return 1 + actions.items.count + (verification == nil ? 0 : 1)
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if item != nil { return evidence.items[index] }
        if index == 0 { return summary }
        if index <= actions.items.count { return actions.items[index - 1] }
        return verification as Any
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        item as? Item === verification
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        guard let item = item as? Item else { return 24 }
        let level = CGFloat(max(0, outlineView.level(forItem: item)))
        let indentation = verification == nil ? 0 : level * outline.indentationPerLevel + 9
        return item.view.height(at: max(1, measuredWidth - indentation))
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        (item as? Item)?.view
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let row = ConfirmationOutlineRow()
        row.hasSeparator = item as? Item !== summary && outlineView.row(forItem: item) < outlineView.numberOfRows - 1
        return row
    }

    private func changePage(ofVerification: Bool, to number: Int) {
        let page = ofVerification ? evidence : actions
        guard page.index != number, page.contains(number) else { return }
        let expanded = verification.map(outline.isItemExpanded) ?? false
        page.index = number
        page.updateItems { [weak self] page in self?.changePage(ofVerification: ofVerification, to: page) }
        outline.reloadData()
        if expanded, let verification { outline.expandItem(verification) }
        let row = ofVerification ? outline.row(forItem: verification) + 1 : 1
        if row < outline.numberOfRows { outline.scrollRowToVisible(row) }
    }

    private final class Page {
        let rows: [HostConfirmationDetails.Row]
        var index = 0
        private(set) var items: [Item] = []

        init(rows: [HostConfirmationDetails.Row]) { self.rows = rows }

        private var count: Int { max(1, (rows.count + HostConfirmationDetails.pageSize - 1) / HostConfirmationDetails.pageSize) }

        func contains(_ page: Int) -> Bool { (0..<count).contains(page) }

        @MainActor func updateItems(_ change: @escaping (Int) -> Void) {
            let start = index * HostConfirmationDetails.pageSize
            items = rows[start..<min(rows.count, start + HostConfirmationDetails.pageSize)].map { Item(.target($0)) }
            if count > 1 { items.append(Item(.paging(index, count, rows.count, change))) }
        }
    }

    private final class Item: NSObject {
        let view: ConfirmationListCell

        @MainActor init(_ content: ConfirmationListCell.Content) { view = ConfirmationListCell(content) }
    }

    private final class ConfirmationListCell: NSTableCellView {
        enum Content {
            case summary(String)
            case target(HostConfirmationDetails.Row)
            case paging(Int, Int, Int, (Int) -> Void)
            case verification(String)
        }

        private let title: HostLabel?
        private let detail: HostLabel?
        private let paging: ConfirmationPagingView?

        init(_ content: Content) {
            switch content {
            case .summary(let text):
                title = HostLabel(text, style: callout, color: .secondaryLabelColor)
                title?.isSelectable = true
                detail = nil
                paging = nil
            case .target(let row):
                title = HostLabel(row.localizedTitle, style: HostTextStyle(size: 12, weight: .medium))
                detail = HostLabel(row.localizedDetail, style: HostTextStyle(size: 10), color: .secondaryLabelColor)
                detail?.isSelectable = true
                paging = nil
            case .paging(let index, let count, let entries, let change):
                title = nil
                detail = nil
                paging = ConfirmationPagingView(index: index, count: count, entries: entries, change: change)
            case .verification(let text):
                title = HostLabel(text, style: callout, color: .secondaryLabelColor)
                title?.accessibilityKind = .heading
                detail = nil
                paging = nil
            }
            super.init(frame: .zero)
            if let title { addSubview(title) }
            if let detail { addSubview(detail) }
            if let paging { addSubview(paging) }
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override var isFlipped: Bool { true }

        func height(at width: CGFloat) -> CGFloat {
            if let paging { return paging.height(at: width) + 8 }
            let titleHeight = title?.size(forWidth: width).height ?? 0
            if let detail { return titleHeight + detail.size(forWidth: width).height + 21 }
            return max(24, titleHeight + 8)
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            needsLayout = true
        }

        override func layout() {
            super.layout()
            paging?.frame = bounds.insetBy(dx: 0, dy: 4)
            guard let title else { return }
            let size = title.size(forWidth: bounds.width)
            title.frame = NSRect(origin: NSPoint(x: 0, y: detail == nil ? (bounds.height - size.height) / 2 : 9),
                                 size: size)
            if let detail {
                detail.frame = NSRect(origin: NSPoint(x: 0, y: title.frame.maxY + 3),
                                      size: detail.size(forWidth: bounds.width))
            }
        }
    }
}

private final class ConfirmationOutlineRow: NSTableRowView {
    var hasSeparator = false

    override func drawSeparator(in dirtyRect: NSRect) {
        guard hasSeparator else { return }
        NSColor.separatorColor.setFill()
        let point = 1 / pixelScale
        NSRect(x: 16, y: bounds.maxY - point, width: max(0, bounds.width - 32), height: point).fill()
    }
}

private final class ConfirmationPagingView: HostView {
    private let previous: NSButton
    private let next: NSButton
    private let pageLabel = HostLabel(localized("Page"))
    private let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let entryCount: HostLabel
    private let change: (Int) -> Void

    init(index: Int, count: Int, entries: Int, change: @escaping (Int) -> Void) {
        self.change = change
        previous = ConfirmationKeyButton(title: localized("Previous")) { change(index - 1) }
        next = ConfirmationKeyButton(title: localized("Next")) { change(index + 1) }
        entryCount = HostLabel(localized("\(entries) entries"), style: HostTextStyle(size: 10), color: .secondaryLabelColor)
        super.init()
        previous.controlSize = .regular
        next.controlSize = .regular
        previous.isEnabled = index > 0
        next.isEnabled = index + 1 < count
        for page in 1...count { popUp.addItem(withTitle: localized("\(page) of \(count)")) }
        popUp.selectItem(at: index)
        popUp.target = self
        popUp.action = #selector(selectPage)
        // VoiceOver names the pop-up by its label, as SwiftUI's Picker links
        // it. Accessibility clients read a pop-up through its cell.
        popUp.setAccessibilityTitleUIElement(pageLabel)
        popUp.cell?.setAccessibilityTitleUIElement(pageLabel)
        for view in [previous, pageLabel, popUp, next, entryCount] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var pickerLabelWidth: CGFloat { pageLabel.intrinsicContentSize.width + 8 }
    private var buttonWidths: CGFloat { previous.intrinsicContentSize.width + next.intrinsicContentSize.width }
    private var pickerMinimum: CGFloat { min(170, pickerLabelWidth + popUp.intrinsicContentSize.width) }
    private var entryWidth: CGFloat { entryCount.intrinsicContentSize.width }
    private func stacks(at width: CGFloat) -> Bool { width < buttonWidths + 24 + pickerMinimum + entryWidth }

    func height(at width: CGFloat) -> CGFloat {
        stacks(at: width) ? 32 + entryCount.intrinsicContentSize.height : 24
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let stacked = stacks(at: width)
        let previousWidth = previous.intrinsicContentSize.width
        let nextWidth = next.intrinsicContentSize.width
        let pickerWidth = max(0, min(170, width - buttonWidths - (stacked ? 16 : 24 + entryWidth)))
        let pickerX = previousWidth + 8
        previous.frame = NSRect(x: 0, y: 0, width: previousWidth, height: 24)
        pageLabel.frame = NSRect(x: pickerX, y: 4, width: pageLabel.intrinsicContentSize.width, height: 16)
        let popUpWidth = max(0, min(popUp.intrinsicContentSize.width, pickerWidth - pickerLabelWidth))
        popUp.frame = NSRect(x: pickerX + pickerWidth - popUpWidth, y: 0, width: popUpWidth, height: 24)
        next.frame = NSRect(x: pickerX + pickerWidth + 8, y: 0, width: nextWidth, height: 24)
        entryCount.frame = NSRect(x: stacked ? 0 : width - entryWidth, y: stacked ? 32 : 5.5,
                                  width: entryWidth, height: entryCount.intrinsicContentSize.height)
    }

    @objc private func selectPage() { change(popUp.indexOfSelectedItem) }
}

/// The title bar remains part of the full-size content view. Keep the glass
/// behind it and fit the sheet to the content layout area below it.
final class HostConfirmationPanelContentView: HostView {
    private let sheet: HostConfirmationSheetView
    private let glass = HostGlassView(glass: .sheet, cornerRadius: 0)

    init(sheet: HostConfirmationSheetView) {
        self.sheet = sheet
        super.init()
        addSubview(glass)
        addSubview(sheet)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var titleBarHeight: CGFloat {
        guard let window else { return 0 }
        // Placement queries fittingSize before the window lays out its safe area.
        let style = window.styleMask.subtracting(.fullSizeContentView)
        return max(safeAreaInsets.top, NSWindow.frameRect(forContentRect: .zero, styleMask: style).height)
    }

    override var fittingSize: NSSize {
        let size = sheet.fittingSize
        return NSSize(width: size.width, height: size.height + titleBarHeight)
    }

    override func layout() {
        super.layout()
        glass.frame = bounds
        sheet.frame = NSRect(x: 0, y: titleBarHeight, width: bounds.width,
                             height: max(0, bounds.height - titleBarHeight))
    }
}
