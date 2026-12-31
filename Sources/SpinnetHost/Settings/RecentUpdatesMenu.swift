import AppKit

final class RecentUpdatesMenu: HostRowMenu {
    struct Entry {
        let heading: String?
        let content: HostMenuRow.Content
        let open: (() -> Void)?
    }

    private static let limit = 5
    private let entries: [Entry]
    private var compact: [NSMenuItem] = []
    private var disclosure: NSMenuItem?
    private var keyMonitor: Any?
    private(set) var list: RecentUpdatesList?

    init(_ entries: [Entry]) {
        self.entries = entries
        super.init()
        for entry in entries.prefix(Self.limit) {
            if let heading = entry.heading { addHeader(heading) }
            addRow(entry.content, perform: entry.open)
        }
        guard entries.count > Self.limit else { return }
        compact = items
        addItem(.separator())
        let item = HostMenuItem(localized("Show All \(entries.count)")) { [weak self] in self?.toggle() }
        item.view = HostMenuActionRow(item: item, kind: .disclosure)
        disclosure = item
        addItem(item)
    }

    required init(coder: NSCoder) { fatalError("Not supported") }

    private func toggle() {
        guard let disclosure else { return }
        if list != nil {
            removeItem(at: 0)
            list = nil
            for (index, item) in compact.enumerated() { insertItem(item, at: index) }
        } else {
            let body = RecentUpdatesList(entries)
            let item = HostMenuItem(localized("Recent Updates")) { [weak body] in body?.chooseHighlightedRow() }
            item.view = body
            list = body
            compact.forEach { removeItem($0) }
            insertItem(item, at: 0)
        }
        disclosure.title = list == nil ? localized("Show All \(entries.count)") : localized("Show Fewer")
        (disclosure.view as? HostMenuActionRow)?.showDisclosure(expanded: list != nil)
    }

    override func menuWillOpen(_ menu: NSMenu) {
        super.menuWillOpen(menu)
        guard disclosure != nil, keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKey(event) == true ? nil : event
        }
    }

    override func menuDidClose(_ menu: NSMenu) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        super.menuDidClose(menu)
    }

    // AppKit forbids changing the items inside menuDidClose.
    func menuNeedsUpdate(_ menu: NSMenu) {
        if keyMonitor == nil, list != nil { toggle() }
    }

    override func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        super.menu(menu, willHighlight: item)
        if item?.view !== list { list?.highlight(nil) }
    }

    @MainActor func handleKey(_ event: NSEvent) -> Bool {
        guard let footer = disclosure?.view as? HostMenuActionRow,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if event.specialKey == .carriageReturn || event.specialKey == .enter || event.charactersIgnoringModifiers == " " {
            if footer.isHighlighted { toggle(); return true }
            if let list, list.selection != nil { list.chooseHighlightedRow(); return true }
        }
        guard let list else { return false }
        let enabled = entries.indices.filter { entries[$0].open != nil }
        let next: Int?
        switch event.specialKey {
        case .home: next = enabled.first
        case .end: next = nil
        case .downArrow: next = enabled.first { $0 > (list.selection ?? -1) }
        case .upArrow: next = enabled.last { $0 < (list.selection ?? entries.count) }
        default: return false
        }
        footer.isHighlighted = next == nil
        list.highlight(next, reveal: true)
        return true
    }
}

final class RecentUpdatesList: HostScrollView {
    private let document = HostView()
    private(set) var rows: [HostMenuRow] = []
    private(set) var selection: Int?
    override var fadeLength: CGFloat { 12 }

    init(_ entries: [RecentUpdatesMenu.Entry]) {
        super.init(frame: .zero)
        drawsBackground = false
        borderType = .noBorder
        installHostScroller()
        autoresizingMask = [.width]
        documentView = document
        rows = entries.map { HostMenuRow($0.content) }
        let width = rows.map { $0.frame.width }.max() ?? HostMenuRow.minimumWidth
        var y: CGFloat = 0
        for (entry, row) in zip(entries, rows) {
            if let heading = entry.heading {
                let label = HostLabel(heading, style: HostTextStyle(size: 11, weight: .semibold), color: HostStyle.Chrome.secondary)
                label.accessibilityKind = .heading
                let inset = HostMenuRow.sideInset + HostMenuRow.padding
                label.frame = NSRect(x: inset, y: y + 4, width: width - 2 * inset, height: 16)
                document.addSubview(label)
                y += 20
            }
            row.frame = NSRect(x: 0, y: y, width: width, height: HostMenuRow.height)
            row.setAvailable(entry.open != nil)
            row.onChoose = { [weak self, open = entry.open] in
                guard let open else { return false }
                self?.enclosingMenuItem?.menu?.cancelTracking()
                open()
                return true
            }
            document.addSubview(row)
            y += row.frame.height
        }
        document.frame.size = NSSize(width: width, height: y)
        frame.size = NSSize(width: width, height: min(300, y))
        document.scroll(.zero)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        if document.frame.width != contentSize.width { document.frame.size.width = contentSize.width }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        trackPointer(.mouseMoved)
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { highlight(nil) }
    override func mouseMoved(with event: NSEvent) {
        let point = document.convert(event.locationInWindow, from: nil)
        highlight(rows.firstIndex { $0.frame.contains(point) && $0.isAvailable })
    }

    func highlight(_ index: Int?, reveal: Bool = false) {
        guard selection != index || reveal else { return }
        if let selection { rows[selection].isHighlighted = false }
        selection = index
        guard let index else { return }
        let row = rows[index]
        row.isHighlighted = true
        if reveal { self.reveal(row.frame, of: document) }
    }

    func chooseHighlightedRow() {
        if let selection { _ = rows[selection].accessibilityPerformPress() }
    }
}
