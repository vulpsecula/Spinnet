import AppKit

/// One entry of a list the user puts in order, with whatever belongs under
/// it. It moves as a whole.
class SettingsReorderBlock: PrivacyVerticalLayout {
    let id: String
    /// Only entries in use have an order.
    var isMovable = true

    init(id: String, bottom: CGFloat = 0) {
        self.id = id
        super.init(bottom: bottom)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}

/// Entries the user puts in order: by their handle, the others making room
/// as it moves, or with ⌥↑ and ⌥↓. Movable entries come first.
final class SettingsReorderListView: PrivacyLayoutView {
    /// The entry and its new place among the movable ones.
    var onMove: (String, Int) -> Void = { _, _ in }
    /// The entry was let go, or moved by a key.
    var onMoveEnd: () -> Void = {}
    private(set) var blocks: [SettingsReorderBlock] = []
    private var dividers: [SettingsRowDividerView] = []
    private var lifted: (block: SettingsReorderBlock, y: CGFloat, grab: CGFloat)?

    override init() {
        super.init()
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var movable: [SettingsReorderBlock] { blocks.filter(\.isMovable) }

    func setBlocks(_ blocks: [SettingsReorderBlock]) {
        for old in self.blocks where !blocks.contains(where: { $0 === old }) { old.removeFromSuperview() }
        for block in blocks where block.superview !== self { addSubview(block) }
        self.blocks = blocks
        while dividers.count < blocks.count - 1 {
            let divider = SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)
            dividers.append(divider)
            addSubview(divider, positioned: .below, relativeTo: nil)
        }
        for (index, divider) in dividers.enumerated() { divider.isHidden = index >= blocks.count - 1 }
        invalidatePrivacyLayout()
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        var y: CGFloat = 0
        for (index, block) in blocks.enumerated() {
            if index > 0 {
                let height = contentHeight(of: dividers[index - 1], width: width)
                place(dividers[index - 1], y: y, width: width, height: height, placing: placing)
                y += height
            }
            let height = block.contentHeight(forWidth: width)
            let shown = lifted.flatMap { $0.block === block ? $0.y : nil } ?? y
            place(block, y: shown, width: width, height: height, placing: placing)
            y += height
        }
        return y
    }

    // MARK: Moving

    /// Where the entry could go from here, for a key or VoiceOver.
    func canMove(_ id: String, by offset: Int) -> Bool {
        guard let place = movable.firstIndex(where: { $0.id == id }) else { return false }
        return movable.indices.contains(place + offset)
    }

    func move(_ id: String, by offset: Int) {
        guard canMove(id, by: offset), let place = movable.firstIndex(where: { $0.id == id }) else { return }
        reorder(id, to: place + offset)
        onMoveEnd()
    }

    private func reorder(_ id: String, to place: Int) {
        var order = movable
        guard let index = order.firstIndex(where: { $0.id == id }) else { return }
        order.insert(order.remove(at: index), at: place)
        blocks = order + blocks.filter { !$0.isMovable }
        onMove(id, place)
        needsLayout = true
        settle()
    }

    /// Entries slide to their places; the one held stays with the pointer.
    private func settle() {
        guard window != nil, !HostStyle.reduceMotion else { return layoutSubtreeIfNeeded() }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = HostStyle.Settings.Disclosure.duration
            context.timingFunction = HostStyle.Settings.Disclosure.timing
            context.allowsImplicitAnimation = true
            layoutSubtreeIfNeeded()
        }
    }

    func beginDrag(_ block: SettingsReorderBlock, with event: NSEvent) {
        guard block.isMovable, movable.count > 1 else { return }
        let point = convert(event.locationInWindow, from: nil)
        lifted = (block, block.frame.minY, point.y - block.frame.minY)
        block.layer?.zPosition = 1
        lift(block, true)
    }

    func drag(with event: NSEvent) {
        guard var lifted else { return }
        _ = autoscroll(with: event)
        let point = convert(event.locationInWindow, from: nil)
        let end = movable.map(\.frame.maxY).max() ?? bounds.height
        lifted.y = min(max(0, point.y - lifted.grab), max(0, end - lifted.block.frame.height))
        self.lifted = lifted
        lifted.block.frame.origin.y = lifted.y
        // It takes the place of one it covers the middle of.
        guard let current = movable.firstIndex(where: { $0 === lifted.block }) else { return }
        let held = lifted.block.frame
        let place = movable.enumerated().filter { index, block in
            index < current ? block.frame.midY <= held.minY : index > current && block.frame.midY < held.maxY
        }.count
        if current != place { reorder(lifted.block.id, to: place) }
    }

    func endDrag() {
        guard let block = lifted?.block else { return }
        lifted = nil
        needsLayout = true
        settle()
        lift(block, false)
        block.layer?.zPosition = 0
        onMoveEnd()
    }

    /// The held entry floats over the others.
    private func lift(_ block: SettingsReorderBlock, _ lifted: Bool) {
        guard let layer = block.layer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.backgroundColor = lifted ? HostStyle.Chrome.window.cgColor : nil
            layer.cornerRadius = lifted ? HostStyle.Settings.Radius.sm : 0
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = lifted ? 0.18 : 0
            layer.shadowRadius = 8
            layer.shadowOffset = CGSize(width: 0, height: 2)
        }
    }
}

/// The grip at the end of an entry that can be moved.
final class SettingsDragHandleView: HostView {
    static let side: CGFloat = 14
    private let icon = HostIconView(.dotsSixVertical, size: SettingsDragHandleView.side, color: HostStyle.Chrome.secondary)
    private weak var block: SettingsReorderBlock?

    init(_ block: SettingsReorderBlock) {
        self.block = block
        super.init()
        addSubview(icon)
        toolTip = localized("Drag to reorder")
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.side, height: HostStyle.Settings.Control.sm) }

    override func layout() {
        super.layout()
        icon.frame = NSRect(x: pixelRounded((bounds.width - icon.size) / 2), y: pixelRounded((bounds.height - icon.size) / 2),
                            width: icon.size, height: icon.size)
    }

    private var list: SettingsReorderListView? { block?.superview as? SettingsReorderListView }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { if let block { list?.beginDrag(block, with: event) } }
    override func mouseDragged(with event: NSEvent) { list?.drag(with: event) }
    override func mouseUp(with event: NSEvent) { list?.endDrag() }
}

/// The part of an entry that answers a click, and ⌥↑ and ⌥↓ while it has
/// the keyboard.
class SettingsReorderButton: PrivacyPlainButton {
    private weak var block: SettingsReorderBlock?
    private var name: String

    init(_ block: SettingsReorderBlock, name: String) {
        self.block = block
        self.name = name
        super.init()
        spokenName = name
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func rename(_ name: String, spoken: String) {
        self.name = name
        spokenName = spoken
    }

    private var list: SettingsReorderListView? { block?.superview as? SettingsReorderListView }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch (flags, event.specialKey) {
        case (.option, .upArrow): move(by: -1)
        case (.option, .downArrow): move(by: 1)
        default: super.keyDown(with: event)
        }
    }

    private func move(by offset: Int) { if let block { list?.move(block.id, by: offset) } }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let block, block.isMovable, let list else { return nil }
        return [(localized("Move \(name) up"), -1), (localized("Move \(name) down"), 1)]
            .filter { list.canMove(block.id, by: $0.1) }
            .map { title, offset in
                NSAccessibilityCustomAction(name: title) { [weak self] in
                    self?.move(by: offset)
                    return true
                }
            }
    }
}
