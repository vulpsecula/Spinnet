import Foundation

/// The focused item and the anchor are always among the selected items.
public struct PluginCollectionSelection: Equatable {
    public let isMultiple: Bool
    public private(set) var position: Int?
    public private(set) var item: PluginPageItem?
    private var group: Set<String> = []
    public private(set) var anchor: String?

    public init(multiple: Bool = false) {
        isMultiple = multiple
    }

    public var focus: String? { item?.id }

    public func items(in window: PluginCollectionWindow) -> [PluginPageItem] {
        guard isMultiple else { return item.map { [$0] } ?? [] }
        return group.compactMap(window.position(of:)).sorted().compactMap(window.item(at:))
    }

    public func contains(_ position: Int, in window: PluginCollectionWindow) -> Bool {
        guard isMultiple else { return self.position == position }
        return window.item(at: position).map { group.contains($0.id) } ?? false
    }

    private mutating func focus(_ item: PluginPageItem, at position: Int) {
        self.item = item
        self.position = position
        if isMultiple { group.insert(item.id) }
    }

    private mutating func focus(_ position: Int, in window: PluginCollectionWindow) {
        guard let item = window.item(at: position) else { return }
        focus(item, at: position)
    }

    init(starting collection: PluginPageCollection, in window: PluginCollectionWindow) {
        self.init(multiple: collection.selection == .multiple)
        if let selected = collection.selected, let position = collection.positions[selected],
           let item = collection.item(at: position) {
            focus(item, at: position)
        } else if let position = collection.selectedIDs.compactMap({ collection.positions[$0] }).min(),
                  let item = collection.item(at: position) {
            focus(item, at: position)
        } else if window.total > 0 {
            if let item = window.item(at: 0) { focus(item, at: 0) } else { position = 0 }
        }
        if isMultiple {
            group.formUnion(collection.selectedIDs)
            anchor = focus
        }
    }

    func carried(into window: PluginCollectionWindow, of collection: PluginPageCollection) -> PluginCollectionSelection {
        var kept = PluginCollectionSelection(multiple: collection.selection == .multiple)
        if window.total > 0 {
            let place = min(position ?? 0, window.total - 1)
            if let focus {
                if let position = window.position(of: focus), let item = window.item(at: position) {
                    kept.focus(item, at: position)
                } else if collection.slice.contains(place) || !window.isWindowed, let item = window.item(at: place) {
                    kept.focus(item, at: place)
                } else {
                    kept.item = item
                    kept.position = place
                }
            } else if let item = window.item(at: place) {
                kept.focus(item, at: place)
            } else {
                kept.position = place
            }
        }
        guard kept.isMultiple else { return kept }
        let present = group.filter { window.position(of: $0) != nil }
        kept.group = present.isEmpty ? Set([kept.focus].compactMap { $0 }) : present
        if !present.isEmpty, kept.focus.map(present.contains) != true,
           let first = present.compactMap(window.position(of:)).min() {
            kept.focus(first, in: window)
        }
        kept.anchor = anchor.flatMap { kept.group.contains($0) ? $0 : nil } ?? kept.focus
        return kept
    }

    @discardableResult
    mutating func select(_ position: Int, in window: PluginCollectionWindow) -> Bool {
        group = []
        anchor = nil
        if let item = window.item(at: position) {
            focus(item, at: position)
            if isMultiple { anchor = item.id }
            return false
        }
        item = nil
        self.position = position
        return true
    }

    mutating func toggle(_ id: String, in window: PluginCollectionWindow) {
        guard isMultiple, let position = window.position(of: id) else { return }
        if group.contains(id) {
            guard group.count > 1 else { return }
            group.remove(id)
            if focus == id, let first = group.compactMap(window.position(of:)).min() {
                focus(first, in: window)
            }
            if anchor == id { anchor = focus }
        } else {
            focus(position, in: window)
            anchor = id
        }
    }

    mutating func extend(to id: String, in window: PluginCollectionWindow) {
        guard isMultiple, let target = window.position(of: id) else { return }
        let start = anchor.flatMap(window.position(of:)) ?? position ?? target
        group = Set((min(start, target)...max(start, target)).compactMap { window.item(at: $0)?.id })
        if anchor == nil { anchor = window.item(at: start)?.id }
        focus(target, in: window)
    }

    mutating func selectAll(in window: PluginCollectionWindow) {
        guard isMultiple, window.total > 0 else { return }
        group = Set(window.heldPositions.compactMap { window.item(at: $0)?.id })
        if focus == nil { focus(0, in: window) }
        if anchor == nil { anchor = focus }
    }

    mutating func focus(within id: String, in window: PluginCollectionWindow) {
        guard let position = window.position(of: id) else { return }
        if isMultiple, group.contains(id) {
            focus(position, in: window)
        } else {
            select(position, in: window)
        }
    }
}
