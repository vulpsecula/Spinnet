import Foundation

extension PluginPageMemory {
    public enum ClickModifier: Equatable {
        case none
        case command
        case shift
    }

    public struct MenuEntry: Equatable {
        public let action: PluginPageItemAction
        public let isChecked: Bool
        public let isEnabled: Bool
    }

    public struct Handled: Equatable {
        public enum Redraw: Equatable {
            case none
            case moved(from: Int?, to: Int?)
            case all
        }

        public var redraw = Redraw.none
        public var focus: String?
        public var reveal: Int?
        public var asksForRange = false
        public var settling = false
        public var selectionChanged: PluginViewEvent?
        public var gesture: ItemGesture?
        public var submitted: PluginViewEvent?

        public init() {}
    }

    @discardableResult
    public mutating func click(at position: Int, modifier: ClickModifier = .none) -> Handled {
        guard let (collection, window, selection) = current, (0..<window.total).contains(position) else { return Handled() }
        var handled = Handled()
        clickedFrom = nil
        if selectsMultiple, let item = window.item(at: position) {
            switch modifier {
            case .command:
                changeSelection { $0.toggle(item.id, in: $1) }
            case .shift:
                changeSelection { $0.extend(to: item.id, in: $1) }
            case .none:
                if selectedItems.count > 1, isSelected(position) { clickedFrom = (position, selection) }
                select(position: position)
            }
            handled.redraw = .all
        } else {
            select(position: position)
            handled.redraw = .moved(from: selection.position, to: position)
        }
        handled.focus = collection.id
        handled.asksForRange = true
        userChangedSelection(&handled)
        return finished(handled)
    }

    @discardableResult
    public mutating func doubleClick(at position: Int) -> Handled {
        var handled = Handled()
        if let clicked = clickedFrom, clicked.position == position, let collection = page?.collection,
           let window = state.windows[collection.id], let item = window.item(at: position) {
            var restored = clicked.selection.carried(into: window, of: collection)
            restored.focus(within: item.id, in: window)
            state.selections[collection.id] = restored
            handled.redraw = .all
            userChangedSelection(&handled)
        } else if !isSelected(position) || selectedPosition != position {
            handled = click(at: position)
        }
        clickedFrom = nil
        perform(page?.collection?.defaultAction, &handled)
        return finished(handled)
    }

    @discardableResult
    public mutating func rightClick(at position: Int) -> Handled {
        guard selectsMultiple, isSelected(position), let item = window?.item(at: position) else { return click(at: position) }
        changeSelection { $0.focus(within: item.id, in: $1) }
        var handled = Handled()
        handled.focus = page?.collection?.id
        handled.redraw = .all
        return finished(handled)
    }

    public func contextMenu(at position: Int) -> [MenuEntry] {
        guard selectsMultiple, isSelected(position), selectedItems.count > 1 else { return itemMenu(at: position) }
        return selectionActions.map { MenuEntry(action: $0, isChecked: isChecked($0), isEnabled: isAvailable($0)) }
    }

    public func itemMenu(at position: Int) -> [MenuEntry] {
        guard let collection = page?.collection, let item = window?.item(at: position) else { return [] }
        return collection.actions(of: item).map { MenuEntry(action: $0, isChecked: $0.isChecked(for: item), isEnabled: true) }
    }

    @discardableResult
    public mutating func choose(_ action: PluginPageItemAction, at position: Int) -> Handled {
        var handled = Handled()
        if !(selectsMultiple && isSelected(position)), selectedPosition != position {
            let before = selectedPosition
            select(position: position)
            handled.redraw = .moved(from: before, to: position)
            userChangedSelection(&handled)
        } else if let item = window?.item(at: position), selectedPosition != position {
            changeSelection { $0.focus(within: item.id, in: $1) }
            handled.redraw = .all
        }
        perform(action, &handled)
        return finished(handled)
    }

    @discardableResult
    public mutating func chooseAlone(_ action: PluginPageItemAction, at position: Int) -> Handled {
        var handled = Handled()
        if selectedPosition != position || selectedItems.count > 1 {
            let before = selectedPosition
            let wasGroup = selectedItems.count > 1
            select(position: position)
            handled.redraw = wasGroup ? .all : .moved(from: before, to: position)
            userChangedSelection(&handled)
        }
        perform(action, &handled)
        return finished(handled)
    }

    @discardableResult
    public mutating func press(_ move: PluginPageCollection.Move, extending: Bool = false) -> Handled? {
        guard let window, let position = window.index(moving: move, from: selectedPosition) else { return nil }
        var handled = Handled()
        if extending, selectsMultiple {
            guard let item = window.item(at: position) else { return nil }
            changeSelection { $0.extend(to: item.id, in: $1) }
            handled.redraw = .all
        } else {
            let before = selectedPosition
            let wasGroup = selectedItems.count > 1
            select(position: position)
            handled.redraw = wasGroup ? .all : .moved(from: before, to: position)
        }
        handled.reveal = position
        handled.asksForRange = true
        userChangedSelection(&handled)
        return finished(handled)
    }

    @discardableResult
    public mutating func selectAll() -> Handled? {
        guard selectsMultiple else { return nil }
        changeSelection { $0.selectAll(in: $1) }
        var handled = Handled()
        handled.redraw = .all
        userChangedSelection(&handled)
        return finished(handled)
    }

    public func searches(_ field: String) -> Bool {
        guard case .textField(let declared)? = page?.component(field) else { return false }
        return declared.collection != nil && declared.collection == page?.collection?.id
    }

    public mutating func pressReturn(in field: String? = nil) -> Handled {
        var handled = Handled()
        if let field, !searches(field) {
            guard let page else { return handled }
            handled.selectionChanged = settleSelection()
            handled.submitted = .pageSubmitted(page: page.id, field: field, values: values, selection: selection)
            return handled
        }
        perform(page?.collection?.defaultAction, &handled)
        return finished(handled)
    }

    public mutating func copySelection() -> Handled? {
        guard let copy = page?.collection?.copyAction, isAvailable(copy) else { return nil }
        var handled = Handled()
        perform(copy, &handled)
        return finished(handled)
    }

    public mutating func reveal(_ position: Int) {
        guard let collection = page?.collection, let window = state.windows[collection.id],
              let viewport = state.viewports[collection.id], !viewport.contains(position) else { return }
        let row = position / window.columns * window.columns
        let first = position < viewport.lowerBound ? row : max(row - (window.rows - 1) * window.columns, 0)
        setViewport(first..<min(first + window.screen, window.total))
    }

    public var isSettlingSelection: Bool { settlingSelection != nil }

    public mutating func settleSelection() -> PluginViewEvent? {
        guard let settling = settlingSelection else { return nil }
        guard settling.page == page?.id, settling.collection == page?.collection?.id,
              let event = selectionChangedEvent, case .selectionChanged(_, _, let items, _) = event else {
            settlingSelection = nil
            return nil
        }
        guard !items.isEmpty else { return nil }
        settlingSelection = nil
        let ids = items.map(\.id)
        guard ids != heardSelection else { return nil }
        heardSelection = ids
        return event
    }

    mutating func reconcileSettlingSelection(before: [String], waitedForItem: Bool, applied: Applied) -> Bool {
        let now = selectedItems.map(\.id)
        let renewed = applied.pageChanged || page?.collection.map { applied.renewed.contains($0.id) } ?? true
        if renewed { clickedFrom = nil }
        if settlingSelection != nil, !renewed {
            if waitedForItem, !now.isEmpty { return true }
            if before == now { return false }
        }
        settlingSelection = nil
        heardSelection = now
        return false
    }

    private mutating func userChangedSelection(_ handled: inout Handled) {
        guard let page, let collection = page.collection, collection.selectionEvents else { return }
        settlingSelection = (page.id, collection.id)
        handled.settling = true
    }

    private mutating func perform(_ action: PluginPageItemAction?, _ handled: inout Handled) {
        guard let action, let gesture = gesture(action) else { return }
        handled.selectionChanged = settleSelection()
        handled.gesture = gesture
    }

    private func finished(_ handled: Handled) -> Handled {
        var handled = handled
        handled.settling = handled.settling && isSettlingSelection
        return handled
    }
}
