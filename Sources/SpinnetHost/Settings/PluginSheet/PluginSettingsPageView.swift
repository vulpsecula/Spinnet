import AppKit
import SpinnetCore

/// The Settings part of a Plugin's sheet: a card per group of settings, then
/// the lists the user orders, each choice with the settings only it uses.
final class PluginSettingsPageView: PrivacyVerticalLayout {
    private let model: PluginSettingsModel?
    private weak var parent: NSViewController?
    private let screenshots: ScreenshotSettingsRowsView?
    private var fields: [String: PluginSettingRowView] = [:]
    private var cards: [String: (content: PrivacyVerticalLayout, card: PrivacyCardLayout)] = [:]
    private var headings: [String: PrivacySectionHeading] = [:]
    private var lists: [String: PluginOrderedView] = [:]
    private var rowPresenter: HostSheetPresenter?

    init(model: PluginSettingsModel?, screenshots: ScreenshotSettingsModel? = nil, parent: NSViewController? = nil) {
        self.model = model
        self.parent = parent
        self.screenshots = screenshots.map(ScreenshotSettingsRowsView.init)
        super.init()
        if let model { observe(model) }
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        var rows: [Row] = []
        func add(_ title: String?, key: String, trailing: (() -> NSView)? = nil, count: String = "", _ card: NSView) {
            let top = rows.isEmpty ? 0 : HostStyle.Settings.Space.s5
            if let title {
                let heading = headings[key] ?? PrivacySectionHeading(title, trailing: trailing?())
                headings[key] = heading
                heading.count = count
                rows.append(Row(view: heading, top: top, bottom: HostStyle.Settings.sectionHeadingGap))
            }
            rows.append(Row(view: card, top: title == nil ? top : 0))
        }
        if let screenshots { add(nil, key: "screenshots", screenshots) } // Not localized: a key
        for section in model?.sections ?? [] {
            switch section.content {
            case .fields(let list):
                let id = "group:" + (section.title ?? "")
                let part = cards[id] ?? {
                    let content = PrivacyVerticalLayout()
                    return (content, PrivacyCardLayout(content: content))
                }()
                cards[id] = part
                part.content.setRows(list.enumerated().flatMap { index, field -> [Row] in
                    let row = Row(view: self.row(for: field, style: .card))
                    return index == 0 ? [row] : [Row(view: SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)), row]
                })
                add(section.title, key: id, part.card)
            case .choices(let field, let uses):
                guard let model, let key = field.key else { continue }
                let list = lists[key] ?? PluginChoicesView(model: model, field: field) { [weak self] in
                    self?.row(for: $0, style: .nested) ?? NSView()
                }
                lists[key] = list
                (list as? PluginChoicesView)?.update(uses: uses)
                let chosen = model.orderedChoices(for: key).count
                add(section.title, key: key, count: chosen == 0 ? localized("Turn on at least one")
                        : chosen > 1 ? localized("Used in this order") : "", list.card)
            case .rows(let field):
                guard let model, let key = field.key else { continue }
                let list = lists[key] ?? PluginListRowsView(model: model, field: field) { [weak self] in self?.edit($0) }
                lists[key] = list
                (list as? PluginListRowsView)?.update()
                add(section.title, key: key, trailing: { (list as? PluginListRowsView)?.add ?? NSView() }, list.card)
            }
        }
        setRows(rows)
    }

    private func row(for field: CommandConfigurationField, style: PluginSettingRowView.Style) -> NSView {
        guard let model, let key = field.key else { return NSView() }
        let row = fields[key] ?? PluginSettingRowView(field, model: model, style: style)
        fields[key] = row
        row.update()
        return row
    }

    /// Shows the setting that still needs the user, with the keyboard in it.
    func focus(_ key: String) {
        guard let row = fields[key] else { return }
        row.scrollToVisible(row.bounds)
        window?.makeFirstResponder(row.focusTarget)
    }

    private func edit(_ edit: ListRowEdit) {
        guard let parent, parent.view.window != nil, rowPresenter == nil else { return }
        let presenter = HostSheetPresenter(onDidDismiss: { [weak self] in self?.rowPresenter = nil })
        rowPresenter = presenter
        presenter.update(isPresented: true, over: parent) {
            let controller = PluginListRowSheetViewController(edit: edit, onSave: { [weak self] cells in
                self?.model?.setRow(cells, at: edit.index, in: edit.key)
                self?.model?.history.seal()
                self?.rowPresenter?.dismissFromSheet()
            }, onCancel: { [weak self] in self?.rowPresenter?.dismissFromSheet() })
            let scale = self.hostEnvironment.textScale
            controller.view.updateHostEnvironment { $0.textScale = scale }
            return controller
        }
    }
}

/// A card of entries the user puts in order.
class PluginOrderedView {
    let list = SettingsReorderListView()
    let card: PrivacyCardLayout

    init() {
        let content = PrivacyVerticalLayout()
        content.append(list)
        card = PrivacyCardLayout(content: content)
    }
}

/// The choices of an `ordered_choices` setting: the ones in use first, in
/// their order, each with its own settings under it.
final class PluginChoicesView: PluginOrderedView {
    private let model: PluginSettingsModel
    private let field: CommandConfigurationField
    private let row: (CommandConfigurationField) -> NSView
    private var blocks: [String: (block: SettingsReorderBlock, choice: PluginChoiceRowView)] = [:]

    init(model: PluginSettingsModel, field: CommandConfigurationField, row: @escaping (CommandConfigurationField) -> NSView) {
        self.model = model
        self.field = field
        self.row = row
        super.init()
        let key = field.key ?? ""
        list.onMove = { model.moveChoice($0, to: $1, for: key, tag: "order") } // Not localized: an undo tag
        list.onMoveEnd = { model.history.seal() }
    }

    func update(uses: [String: [CommandConfigurationField]]) {
        let key = field.key ?? ""
        let chosen = model.orderedChoices(for: key)
        list.setBlocks((chosen + field.choices.filter { !chosen.contains($0) }).map { choice in
            let part = blocks[choice] ?? {
                let block = SettingsReorderBlock(id: choice)
                let view = PluginChoiceRowView(field.displayTitle(forChoice: choice), in: block) { [model] in
                    model.setChoice(choice, enabled: !model.orderedChoices(for: key).contains(choice), for: key)
                    model.history.seal()
                }
                return (block, view)
            }()
            blocks[choice] = part
            let isOn = chosen.contains(choice)
            part.block.isMovable = isOn
            part.choice.update(isOn: isOn, isMovable: isOn && chosen.count > 1)
            let own = isOn ? uses[choice] ?? [] : []
            part.block.setRows([PrivacyVerticalLayout.Row(view: part.choice)] + own.enumerated().map { index, field in
                .init(view: row(field), bottom: index == own.count - 1 ? HostStyle.Settings.Space.s2 : 0)
            })
            return part.block
        })
    }
}

/// One choice: a check box, its name, and the grip while it has an order.
final class PluginChoiceRowView: PrivacyLayoutView {
    private let check = SettingsCheckView()
    private let title: HostLabel
    private let button: CheckButton
    private let handle: SettingsDragHandleView

    init(_ name: String, in block: SettingsReorderBlock, onToggle: @escaping () -> Void) {
        title = HostLabel(name, style: HostStyle.Settings.Font.body)
        title.accessibilityKind = .hidden
        button = CheckButton(block, name: name)
        handle = SettingsDragHandleView(block)
        super.init()
        setAccessibilityElement(false)
        button.onPress = onToggle
        for view in [check, title, button, handle] as [NSView] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(isOn: Bool, isMovable: Bool) {
        check.isOn = isOn
        button.isOn = isOn
        handle.isHidden = !isMovable
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let gap = HostStyle.Settings.Space.s3
        let grip = handle.intrinsicContentSize
        let x = PluginSettingRowView.choiceIndent
        let end = width - inset - grip.width - gap
        let titleHeight = title.size(forWidth: end - x).height
        let height = max(HostStyle.Settings.Control.lg, titleHeight + 2 * HostStyle.Settings.Space.s2)
        place(check, x: inset, y: (height - SettingsCheckView.side) / 2, width: SettingsCheckView.side, height: SettingsCheckView.side, placing: placing)
        place(title, x: x, y: (height - titleHeight) / 2, width: end - x, height: titleHeight, placing: placing)
        place(button, y: 0, width: end, height: height, placing: placing)
        place(handle, x: width - inset - grip.width, y: (height - grip.height) / 2, width: grip.width, height: grip.height, placing: placing)
        return height
    }

    private final class CheckButton: SettingsReorderButton {
        var isOn = false {
            didSet { if isOn != oldValue { NSAccessibility.post(element: self, notification: .valueChanged) } }
        }
        override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
        override func accessibilityValue() -> Any? { NSNumber(value: isOn ? 1 : 0) }
    }
}

/// The rows of a `list` setting. A click opens one; Undo brings back one
/// that was removed.
final class PluginListRowsView: PluginOrderedView {
    private let model: PluginSettingsModel
    private let field: CommandConfigurationField
    private let edit: (ListRowEdit) -> Void
    private var rows: [PluginListRowView] = []
    private let empty: SettingsReorderBlock
    private let problem = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refused)
    private lazy var problemBlock: SettingsReorderBlock = {
        let block = SettingsReorderBlock(id: "problem", bottom: HostStyle.Settings.Space.s2) // Not localized: an identity
        block.isMovable = false
        let row = PrivacyVerticalLayout(inset: HostStyle.Settings.Space.s4, top: HostStyle.Settings.Space.s2)
        row.append(problem)
        block.append(row)
        return block
    }()
    private(set) lazy var add: HostCapsuleButton = {
        let button = HostCapsuleButton(title: localized("Add"), height: HostStyle.Settings.Control.sm) { [weak self] in self?.addRow() }
        button.accessibleName = localized("Add a row to \(field.displayTitle)")
        return button
    }()

    init(model: PluginSettingsModel, field: CommandConfigurationField, edit: @escaping (ListRowEdit) -> Void) {
        self.model = model
        self.field = field
        self.edit = edit
        empty = SettingsReorderBlock(id: "empty") // Not localized: an identity
        empty.isMovable = false
        empty.append(SettingsControlRow(title: localized("No rows yet")))
        super.init()
        let key = field.key ?? ""
        list.onMove = { [weak self] id, place in
            guard let self, let index = self.rows.firstIndex(where: { $0.id == id }) else { return }
            self.rows.insert(self.rows.remove(at: index), at: place)
            model.moveRow(at: index, to: place, in: key, tag: "order") // Not localized: an undo tag
        }
        list.onMoveEnd = { model.history.seal() }
    }

    func update() {
        let key = field.key ?? ""
        let cells = model.rows(for: key)
        while rows.count < cells.count { rows.append(PluginListRowView()) }
        if rows.count > cells.count { rows.removeLast(rows.count - cells.count) }
        for (index, row) in rows.enumerated() {
            let name = rowName(cells[index], field: field, index: index)
            row.update(name: name, summary: rowSummary(cells[index], field: field, name: name), isMovable: cells.count > 1,
                       open: { [weak self] in self?.open(row) }, remove: { [weak self] in self?.remove(row) })
        }
        problem.text = model.problem(for: field) ?? ""
        list.setBlocks((rows.isEmpty ? [empty] : rows) + (problem.text.isEmpty ? [] : [problemBlock]))
        add.isEnabled = cells.count < (field.maxRows ?? CommandConfigurationField.listRowLimit)
    }

    private func open(_ row: PluginListRowView) {
        guard let key = field.key, let index = rows.firstIndex(where: { $0 === row }) else { return }
        edit(ListRowEdit(field: field, key: key, index: index, cells: model.rows(for: key)[index], isNew: false))
    }

    private func remove(_ row: PluginListRowView) {
        guard let key = field.key, let index = rows.firstIndex(where: { $0 === row }) else { return }
        rows.remove(at: index)
        list.setBlocks(rows)
        model.removeRow(at: index, from: key)
        model.history.seal()
    }

    private func addRow() {
        guard let key = field.key else { return }
        let cells = Dictionary(uniqueKeysWithValues: field.columns.map { ($0.key, "") })
        edit(ListRowEdit(field: field, key: key, index: model.rows(for: key).count, cells: cells, isNew: true))
    }
}

/// One row of a `list` setting: what it is called and the rest of it, a
/// button that removes it, and its grip.
final class PluginListRowView: SettingsReorderBlock {
    private let line: Line

    init() {
        let block = Line()
        line = block
        super.init(id: UUID().uuidString)
        block.attach(to: self)
        append(block)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(name: String, summary: String?, isMovable: Bool, open: @escaping () -> Void, remove: @escaping () -> Void) {
        line.update(name: name, summary: summary, isMovable: isMovable, open: open, remove: remove)
    }

    private final class Line: PrivacyLayoutView {
        private let text = SettingsRowLines("", lineLimit: 1)
        private let remove = PrivacyPlainButton(icon: HostIconView(.trash2, size: 16, color: HostStyle.Chrome.secondary),
                                                side: HostStyle.Settings.Control.sm)
        private var button: SettingsReorderButton?
        private var handle: SettingsDragHandleView?

        override init() {
            super.init()
            setAccessibilityElement(false)
            text.title.accessibilityKind = .hidden
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func attach(to block: SettingsReorderBlock) {
            let button = SettingsReorderButton(block, name: "")
            let handle = SettingsDragHandleView(block)
            self.button = button
            self.handle = handle
            for view in [text, button, remove, handle] as [NSView] { addSubview(view) }
        }

        func update(name: String, summary: String?, isMovable: Bool, open: @escaping () -> Void, remove action: @escaping () -> Void) {
            text.title.text = name
            text.update(detail: summary)
            button?.rename(name, spoken: localized("Edit \(name)"))
            button?.spokenValue = summary
            button?.toolTip = localized("Edit")
            button?.onPress = open
            remove.spokenName = localized("Remove \(name)")
            remove.toolTip = localized("Remove")
            remove.onPress = action
            handle?.isHidden = !isMovable
        }

        override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
            let inset = HostStyle.Settings.Space.s4
            let gap = HostStyle.Settings.Space.s2
            let grip = handle?.intrinsicContentSize ?? .zero
            let side = remove.intrinsicContentSize
            let gripX = width - inset - grip.width
            let removeX = gripX - gap - side.width
            let textWidth = max(1, removeX - gap - inset)
            let textHeight = text.contentHeight(forWidth: textWidth)
            let height = max(HostStyle.Settings.Control.lg, textHeight + 2 * HostStyle.Settings.Space.s2)
            place(text, x: inset, y: (height - textHeight) / 2, width: textWidth, height: textHeight, placing: placing)
            if let button { place(button, y: 0, width: removeX - gap, height: height, placing: placing) }
            place(remove, x: removeX, y: (height - side.height) / 2, width: side.width, height: side.height, placing: placing)
            if let handle { place(handle, x: gripX, y: (height - grip.height) / 2, width: grip.width, height: grip.height, placing: placing) }
            return height
        }
    }
}
