import AppKit
import Carbon
import SpinnetCore

enum RadialMenuPresentationMode {
    case runtime
    case editor
}

enum AlternateActionMode: String, CaseIterable {
    case rightClick
    case alternateRing
}

private final class RadialMenuEditButton: NSButton {
    var contextMenuProvider: (() -> NSMenu?)?

    /// The boards' Edit capsule: white, a soft shadow, the title in the
    /// accent.
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1.5), xRadius: (bounds.height - 3) / 2,
                                 yRadius: (bounds.height - 3) / 2)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(srgbRed: 20 / 255, green: 40 / 255, blue: 90 / 255, alpha: 0.24)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        let dark = effectiveAppearance.isDark
        (dark ? NSColor(srgbRed: 58 / 255, green: 62 / 255, blue: 80 / 255, alpha: 0.96) : NSColor(white: 1, alpha: 0.94)).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        if isHighlighted {
            NSColor.black.withAlphaComponent(0.06).setFill()
            shape.fill()
        }
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.controlAccentColor
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
    var draggingEnteredProvider: ((NSDraggingInfo) -> NSDragOperation)?
    var draggingUpdatedProvider: ((NSDraggingInfo) -> NSDragOperation)?
    var performDragProvider: ((NSDraggingInfo) -> Bool)?
    var draggingExitedProvider: (() -> Void)?

    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenuProvider?() ?? super.menu(for: event)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEnteredProvider?(sender) ?? super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingUpdatedProvider?(sender) ?? super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        performDragProvider?(sender) ?? super.performDragOperation(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        draggingExitedProvider?()
        super.draggingExited(sender)
    }
}

final class RadialMenuView: NSView {
    private struct MenuFontCacheKey: Hashable {
        let font: MenuAppearanceConfiguration.MenuFont
        let weight: MenuAppearanceConfiguration.MenuFontWeight
        let baseSize: Int
    }

    private struct MenuTitleLayoutCacheKey: Hashable {
        let title: String
        let widthBucket: Int
        let baseSize: Int
        let font: MenuAppearanceConfiguration.MenuFont
        let weight: MenuAppearanceConfiguration.MenuFontWeight
    }

    private struct MenuTitleDrawingMetrics {
        let point: CGPoint
        let layout: MenuTitleLayout
        let rect: NSRect
        let editButtonRect: NSRect
        /// Where the Menu Item Icon is drawn, above the title; nil for an
        /// empty Slot.
        let iconRect: NSRect?
    }

    /// A Menu Item Icon as the Menu draws it: the system symbol, its square
    /// and its colour, resolved for the Menu's appearance.
    struct MenuIconDrawing: Equatable {
        let symbolName: String
        let rect: NSRect
        let color: NSColor
        /// The package picture drawn instead of the symbol, chosen for the
        /// Menu's Light or Dark theme; nil for a symbol.
        var pictureURL: URL? = nil
        /// The picture `pictureURL` belongs to, and the theme it is drawn in.
        var picture: MenuItemIcon.Picture? = nil
        var isDark = false
        /// The picture is tinted with `color`, like a symbol.
        var isTemplate = false
        /// How opaque a picture is drawn: full-colour pictures fade where
        /// a symbol takes the dimmed colour, and rest a little faded.
        var opacity: CGFloat = 1
        /// How much of a full-colour picture's colour is kept: a resting one
        /// gives up a little, so the logos round the ring stay quiet.
        var saturation: CGFloat = 1
    }

    private struct MenuIconImageKey: Hashable {
        let symbolName: String
        let side: Int
        let color: NSColor
        let picture: MenuItemIcon.Picture?
        let isDark: Bool
        let isTemplate: Bool
        let opacity: CGFloat
        let saturation: CGFloat
    }
    private var menuIconImageCache: [MenuIconImageKey: NSImage] = [:]

    static let libraryPresetPasteboardType = NSPasteboard.PasteboardType(
        "com.spinnet.library-preset"
    )
    static let slotPasteboardType = NSPasteboard.PasteboardType(
        "com.spinnet.menu-slot"
    )
    private static let textPasteboardType = NSPasteboard.PasteboardType.string

    private var layout: RadialMenuLayout
    private var slots: [MenuSlotPresentation]
    private var menuFontCache: [MenuFontCacheKey: NSFont] = [:]
    private var menuTitleLayoutCache: [MenuTitleLayoutCacheKey: MenuTitleLayout] = [:]
    private var cachedSlotPaths: [Int: NSBezierPath] = [:]
    private var cachedPathLayout: RadialMenuLayout?
    private var cachedPathCanvas: NSRect?
    private let presentationMode: RadialMenuPresentationMode
    private var currentApp: CurrentApp?
    private var currentAppIcon: NSImage?
    /// What the Menu Editor's centre shows, as its model says; Editor Mode
    /// only.
    private var editorCentre = MenuEditorCentre.defaultMenu
    private let allowsEditing: Bool
    private let previewScale: CGFloat
    private let previewCanvasDiameter: CGFloat?
    /// Whether an Editor Mode canvas draws the Menu at its own size instead
    /// of fitting it to the canvas: Settings shows it as the boards do.
    private let drawsAtMenuSize: Bool
    private var appearanceConfiguration = MenuAppearanceConfiguration()
    private var trackingArea: NSTrackingArea?
    private var editorMouseDownIndex: Int?
    private var editorMouseDownIsEdit = false
    private var editorDragStarted = false
    private var contextMenuIndex: Int?
    private(set) var hoveredIndex: Int?
    private var editButtons: [Int: NSButton] = [:]
    private(set) var selectedIndex: Int? {
        didSet {
            if oldValue != selectedIndex {
                if pressedIndex != selectedIndex { pressedIndex = nil }
                invalidateSlot(at: oldValue)
                invalidateSlot(at: selectedIndex)
                updateRaiseTargets()
                scheduleRuntimeHint()
                NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
            }
        }
    }

    /// Whether an editing Menu shows its selected Slot raised, with Edit and
    /// its hint: while the pointer is on it or the keyboard moved to it. The
    /// selection itself stays when the pointer leaves the Slots, as the
    /// target of Return and Command-E.
    private(set) var editorShowsSelection = true {
        didSet {
            guard oldValue != editorShowsSelection else { return }
            invalidateSlot(at: selectedIndex)
            updateRaiseTargets()
        }
    }

    var alternateActionMode: AlternateActionMode = .rightClick {
        didSet {
            guard oldValue != alternateActionMode else { return }
            clearSelection()
            updateFrameSize(for: layout)
            needsDisplay = true
        }
    }
    /// The Slot whose Alternate Ring is open. The blur behind the Menu is
    /// cut to the ring too, so it follows each change: a stale cut left a
    /// grey ring of glass behind after the ring closed.
    private(set) var alternateRingItemIndex: Int? {
        didSet { if alternateRingItemIndex != oldValue { onGlassShapeChange?() } }
    }
    private(set) var selectedAlternateIndex: Int? {
        didSet { if selectedAlternateIndex != oldValue { onGlassShapeChange?() } }
    }

    var onPrimarySelection: ((Int) -> Void)?
    var onAlternateSelection: ((Int) -> Void)?
    var onAlternateActionSelection: ((Int, ActionID) -> Void)?
    var onPrepareAlternateRing: (() -> Bool)?
    var onCancel: (() -> Void)?
    var onEditorSelection: ((Int) -> Void)?
    var onEditorEditRequested: ((Int) -> Void)?
    var onEditorSlotDeleteRequested: ((Int) -> Void)?
    /// Empties a Slot for the App being edited.
    var onEditorSlotEmptyRequested: ((Int) -> Void)?
    /// Returns a Slot to the default Menu's Menu Item for the App being
    /// edited.
    var onEditorSlotResetRequested: ((Int) -> Void)?
    /// Fills an Empty Slot with a Library Preset dropped on it.
    var onPresetDrop: ((String, Int) -> Bool)?
    /// Adds a new Slot at the index for a Library Preset dropped on an
    /// occupied Slot.
    var onPresetInsert: ((String, Int) -> Bool)?
    var onSlotDrop: (([UUID], UUID) -> Bool)?
    /// Removes the Slot at the index at once: it was dragged off the Menu
    /// and let go. Returns whether it went.
    var onEditorSlotRemove: ((Int) -> Bool)?
    /// A Slot drag under way, for the stage's remove well; nil when none.
    var onSlotDragPhase: ((SlotDragPhase?) -> Void)?
    /// A Library Preset's name and icon, to show it where it would land.
    var presetPreview: ((String) -> (title: String, icon: MenuItemIcon)?)?

    enum SlotDragPhase: Equatable { case moving, removing }

    /// Where a Library Preset dragged over the Menu would go, as the drag
    /// design has it: its Slot's middle replaces or fills that Slot, the
    /// fifth at either side adds a new Slot there, and the Hub fills the
    /// first Empty Slot or adds one after the last.
    enum PresetDropTarget: Equatable {
        case fill(Int)
        case replace(Int)
        case insert(Int)
        case full
    }
    private(set) var presetDropTarget: PresetDropTarget?
    /// The Preset shown on the Menu while it is over a target.
    private var incomingPreset: (id: String, title: String, icon: MenuItemIcon)?
    /// The target Slot's own presentation while the Preset shows in it.
    private var incomingOriginal: (index: Int, slot: MenuSlotPresentation)?
    /// The Slot the Preset shows in, or the new Slot opened for it.
    private(set) var presetIncomingIndex: Int?
    /// The drop was taken: the opened Slot waits for the Menu to come back
    /// with the new one, so nothing closes and reopens.
    private var awaitsInsertedSlot = false
    private static let insertionPlaceholderID = UUID()

    /// Where a Library Preset being dragged would add a new Slot, if it
    /// would.
    var libraryInsertionIndex: Int? {
        if case .insert(let index) = presetDropTarget { return index }
        return nil
    }
    private(set) var editorSlots: [EditorMenuSlot] = []
    private var dragOriginalSlots: [EditorMenuSlot]?
    private var draggedSlotID: UUID?
    private var dragDirection: CircularSlotReorder.Direction?
    private var previousDragAngle: CGFloat?
    private var slotArcOrigins: [UUID: SlotArc] = [:]
    private var slotMotionStarted: TimeInterval = 0
    private var slotMotionProgress: CGFloat = 0
    private var slotMotionTimer: Timer?
    private var slotMotionDuration: TimeInterval = 0.18
    /// Where the dragged Slot's gap was before the ring closed over it.
    private var gapBeforeRemoval: Int?
    /// Set while a dragged Slot is off the Menu: the ring closes over it,
    /// and letting go removes it.
    private(set) var dragRemovalArmed = false {
        didSet {
            guard dragRemovalArmed != oldValue else { return }
            (dragRemovalArmed ? NSCursor.disappearingItem : NSCursor.arrow).set()
            needsDisplay = true
        }
    }

    /// A Slot or a Library Preset is being dragged on the Menu: hints and
    /// Edit step aside.
    private var isDragUnderWay: Bool { dragOriginalSlots != nil || incomingBaseSlots != nil }

    var slotDragPlaceholderIndex: Int? {
        guard let draggedSlotID else { return nil }
        return editorSlots.firstIndex { $0.id == draggedSlotID }
    }

    /// Where a Slot sits on the ring: its centre and its width, in turns
    /// clockwise from 12 o'clock.
    struct SlotArc: Equatable {
        var centre: CGFloat
        var width: CGFloat
    }

    /// A Slot's arc as drawn: moving along the ring while Slots are dragged
    /// into a new order, and growing or giving way while Slots are added or
    /// removed. Complete Slots move, not their labels separately.
    func slotArc(at index: Int) -> SlotArc {
        let count = CGFloat(max(slots.count, 1))
        let target = SlotArc(centre: CGFloat(index) / count, width: 1 / count)
        guard slotDragPlaceholderIndex != index, editorSlots.indices.contains(index),
              let origin = slotArcOrigins[editorSlots[index].id] else { return target }
        let eased = 1 - pow(1 - slotMotionProgress, 3)
        var turn = target.centre - origin.centre
        turn -= turn.rounded()
        return SlotArc(centre: origin.centre + turn * eased, width: origin.width + (target.width - origin.width) * eased)
    }

    /// A Slot's position in Slot steps, fractional while it moves, taken
    /// the short way round from its index.
    func displayedSlotPosition(at index: Int) -> CGFloat {
        let count = CGFloat(max(slots.count, 1))
        var position = slotArc(at: index).centre * count
        while position - CGFloat(index) > count / 2 { position -= count }
        while position - CGFloat(index) < -count / 2 { position += count }
        return position
    }

    private var currentSlotArcs: [UUID: SlotArc] {
        Dictionary(uniqueKeysWithValues: editorSlots.indices.map { (editorSlots[$0].id, slotArc(at: $0)) })
    }

    /// Moves every Slot from where it was drawn to its place. A new Slot
    /// opens from nothing where it goes in; the Slots beside a removed one
    /// close over its gap.
    private func animateSlotArcs(from arcs: [UUID: SlotArc], duration: TimeInterval = 0.18) {
        stopSlotMotion()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !arcs.isEmpty else { return }
        var origins: [UUID: SlotArc] = [:]
        for index in editorSlots.indices {
            let id = editorSlots[index].id
            if let arc = arcs[id] { origins[id] = arc; continue }
            // New: a sliver at the edge it opens from.
            if let previous = editorSlots[..<index].last(where: { arcs[$0.id] != nil }), let arc = arcs[previous.id] {
                origins[id] = SlotArc(centre: arc.centre + arc.width / 2, width: 0)
            } else if let next = editorSlots[(index + 1)...].first(where: { arcs[$0.id] != nil }), let arc = arcs[next.id] {
                origins[id] = SlotArc(centre: arc.centre - arc.width / 2, width: 0)
            }
        }
        slotArcOrigins = origins
        slotMotionDuration = duration
        slotMotionStarted = ProcessInfo.processInfo.systemUptime
        slotMotionProgress = 0
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.slotMotionProgress = min(1, max(0,
                (ProcessInfo.processInfo.systemUptime - self.slotMotionStarted) / self.slotMotionDuration))
            if self.slotMotionProgress >= 1 { self.stopSlotMotion() }
            self.invalidateSlotPaths()
            self.layoutEditButtons()
            self.needsDisplay = true
        }
        slotMotionTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    private func stopSlotMotion() {
        slotMotionTimer?.invalidate()
        slotMotionTimer = nil
        slotArcOrigins.removeAll(keepingCapacity: true)
        invalidateSlotPaths()
    }

    /// Whether Slots may be added, moved and deleted here: only in the
    /// default Menu, never while an App's App Overrides are edited.
    private var allowsSlotArrangement = true

    func updateEditorSlots(
        _ slots: [EditorMenuSlot],
        appearance: MenuAppearanceConfiguration,
        allowsArrangement: Bool = true
    ) {
        allowsSlotArrangement = allowsArrangement
        if let original = dragOriginalSlots {
            if slots == original, appearance == appearanceConfiguration, allowsArrangement { return }
            if slots == editorSlots { finishSlotMovePreview() } else { cancelSlotMovePreview() }
        }
        // A Preset drag's showing stays through a refresh that changes
        // nothing.
        if let base = incomingBaseSlots, !awaitsInsertedSlot, slots == base,
           appearance == appearanceConfiguration, allowsArrangement { return }
        // Slots added, removed or reordered move to their new places; a
        // Slot opened for a dropped Preset becomes the new Slot in place.
        var previousArcs = editorSlots.map(\.id) != slots.map(\.id) && !editorSlots.isEmpty && window != nil
            ? currentSlotArcs : [:]
        if let placeholder = previousArcs[Self.insertionPlaceholderID] {
            let known = Set(editorSlots.map(\.id))
            if let added = slots.first(where: { !known.contains($0.id) }) { previousArcs[added.id] = placeholder }
            previousArcs[Self.insertionPlaceholderID] = nil
        }
        if presetIncomingIndex != nil || awaitsInsertedSlot { resetIncomingState() }
        editorSlots = slots
        update(slots: slots.map(\.presentation), appearance: appearance)
        if !previousArcs.isEmpty { animateSlotArcs(from: previousArcs, duration: 0.32) }
        // The initial configuration can compare equal before the view has
        // applied its fitted geometry or effective appearance.
        if self.appearance == nil { applyAppearance(appearance) }
    }

    /// Shows `order` as the Menu's Slots for a moment, every Slot moving
    /// from where it is drawn. Only a drop commits it to the model.
    private func showTransientSlots(_ order: [EditorMenuSlot], selecting selected: Int?) {
        let arcs = currentSlotArcs
        let countChanged = order.count != editorSlots.count
        editorSlots = order
        slots = order.map(\.presentation)
        if countChanged { layout = previewLayout(for: appearanceConfiguration) }
        selectedIndex = selected
        animateSlotArcs(from: arcs)
        invalidateSlotPaths()
        rebuildEditButtons()
        updateRaiseTargets()
        needsDisplay = true
    }

    /// Transient ordering is view state; only the drop commits to the model.
    @discardableResult
    func previewSlotMove(id: UUID, to target: Int) -> Bool {
        guard presentationMode == .editor, allowsEditing,
              (dragOriginalSlots ?? editorSlots).indices.contains(target),
              (dragOriginalSlots ?? editorSlots).contains(where: { $0.id == id }) else { return false }
        if dragOriginalSlots == nil { dragOriginalSlots = editorSlots }
        draggedSlotID = id
        guard let original = dragOriginalSlots,
              let source = original.firstIndex(where: { $0.id == id }) else { return false }
        let plan = CircularSlotReorder(count: original.count, source: source, target: target,
                                       preferredDirection: dragDirection ?? .clockwise)
        if source != target { dragDirection = plan.direction }
        let reordered = plan.order.map { original[$0] }
        guard editorSlots != reordered else {
            layoutEditButtons()
            needsDisplay = true
            return true
        }
        showTransientSlots(reordered, selecting: target)
        return true
    }

    /// The dragged Slot is off the Menu: the ring closes over its gap, as
    /// it will once the Slot is gone.
    private func previewSlotRemoval() {
        guard let id = draggedSlotID, editorSlots.contains(where: { $0.id == id }) else { return }
        gapBeforeRemoval = slotDragPlaceholderIndex
        showTransientSlots(editorSlots.filter { $0.id != id }, selecting: nil)
    }

    /// Back on the Menu: its gap opens again where it was.
    private func restoreAfterRemovalPreview() {
        guard let id = draggedSlotID, let original = dragOriginalSlots,
              !editorSlots.contains(where: { $0.id == id }),
              let source = original.firstIndex(where: { $0.id == id }) else { return }
        let target = min(gapBeforeRemoval ?? source, original.count - 1)
        gapBeforeRemoval = nil
        let plan = CircularSlotReorder(count: original.count, source: source, target: target,
                                       preferredDirection: dragDirection ?? .clockwise)
        showTransientSlots(plan.order.map { original[$0] }, selecting: target)
    }

    func cancelSlotMovePreview() {
        dragRemovalArmed = false
        gapBeforeRemoval = nil
        guard let original = dragOriginalSlots else { return }
        // The Slots slide back to where they were.
        let arcs = currentSlotArcs
        stopSlotMotion()
        let countChanged = original.count != editorSlots.count
        editorSlots = original
        slots = original.map(\.presentation)
        if countChanged { layout = previewLayout(for: appearanceConfiguration) }
        selectedIndex = original.firstIndex(where: { $0.id == draggedSlotID })
        dragOriginalSlots = nil
        draggedSlotID = nil
        dragDirection = nil
        previousDragAngle = nil
        if window != nil { animateSlotArcs(from: arcs) }
        invalidateSlotPaths()
        rebuildEditButtons()
        updateRaiseTargets()
        needsDisplay = true
    }

    /// Keeps the order a drop chose: the Menu that comes back from the model
    /// is the one already on screen, so nothing jumps back first.
    private func finishSlotMovePreview() {
        dragRemovalArmed = false
        gapBeforeRemoval = nil
        guard dragOriginalSlots != nil else { return }
        dragOriginalSlots = nil
        draggedSlotID = nil
        dragDirection = nil
        previousDragAngle = nil
        invalidateSlotPaths()
        rebuildEditButtons()
        needsDisplay = true
    }
    var editorAccentColor: NSColor = .controlAccentColor {
        didSet { needsDisplay = true }
    }

    init(
        slots: [MenuSlotPresentation],
        mode: RadialMenuPresentationMode = .runtime,
        allowsEditing: Bool = true,
        previewScale: CGFloat = 1,
        previewCanvasDiameter: CGFloat? = nil,
        drawsAtMenuSize: Bool = false
    ) {
        self.slots = slots
        self.drawsAtMenuSize = drawsAtMenuSize
        self.presentationMode = mode
        self.allowsEditing = allowsEditing
        self.previewScale = max(previewScale, 0.1)
        self.previewCanvasDiameter = previewCanvasDiameter.map { max($0, 1) }
        let layout = RadialMenuLayout(
            itemCount: max(slots.count, 1),
            innerRadius: 38 * self.previewScale,
            outerRadius: 142 * self.previewScale,
            itemCenterRadius: MenuAppearanceConfiguration.itemCenterRadiusRatio * 142 * self.previewScale
        )
        self.layout = layout
        super.init(
            frame: CGRect(
                x: 0,
                y: 0,
                width: self.previewCanvasDiameter ?? layout.contentDiameter,
                height: self.previewCanvasDiameter ?? layout.contentDiameter
            )
        )
        // The Menu is drawn with the layout fitted to its canvas, so the Edit
        // controls have to start from that same layout rather than the
        // unfitted one the stored property needs before initialisation.
        self.layout = previewLayout(for: appearanceConfiguration)
        updateFrameSize(for: self.layout)
        switch mode {
        case .runtime:
            setAccessibilityRole(.menu)
            setAccessibilityLabel(localized("Spinnet Menu"))
            setAccessibilityHelp(
                localized("Use the arrow keys and Return for a Primary Action. Right-click to choose from the configured Actions.")
            )
        case .editor:
            setAccessibilityRole(.group)
            setAccessibilityLabel(localized("Editor Mode Menu"))
            if allowsEditing {
                setAccessibilityHelp(
                    localized("Left-click a Menu Slot to focus it. Use the in-slot Edit button to configure an occupied Slot, double-click an occupied Slot, or right-click for details and actions. Press Return, Space, or Command-E to edit the focused Slot. Actions do not execute in Editor Mode.")
                )
                registerForDraggedTypes([
                    Self.libraryPresetPasteboardType,
                    Self.textPasteboardType,
                    Self.slotPasteboardType
                ])
                rebuildEditButtons()
            } else {
                setAccessibilityHelp(
                    localized("Move the pointer over a Menu Slot to inspect its Appearance. Actions and Menu edits are disabled in Editor Mode.")
                )
            }
        }
        setAccessibilityValue(noSelectionAccessibilityValue)
    }

    convenience init(
        items: [MenuItemPresentation],
        mode: RadialMenuPresentationMode = .runtime,
        allowsEditing: Bool = true,
        previewScale: CGFloat = 1,
        previewCanvasDiameter: CGFloat? = nil
    ) {
        self.init(
            slots: items.map(MenuSlotPresentation.occupied),
            mode: mode,
            allowsEditing: allowsEditing,
            previewScale: previewScale,
            previewCanvasDiameter: previewCanvasDiameter
        )
    }

    required init?(coder: NSCoder) {
        fatalError("RadialMenuView is not decoded from a nib")
    }

    override var acceptsFirstResponder: Bool {
        presentationMode == .runtime || allowsEditing
    }

    override func cancelOperation(_ sender: Any?) {
        guard presentationMode == .runtime else { return }
        if cancelAlternateRing() { return }
        onCancel?()
    }

    func clearSelection() {
        closeAlternateRing()
        selectedIndex = nil
        if hoveredIndex != nil {
            hoveredIndex = nil
            invalidateSlotPaths()
        }
        updateAccessibilityValue()
    }

    /// Applies the smallest update needed by the Editor Mode Menu. Appearance
    /// changes arrive for every Slider sample, so reloading unchanged Menu
    /// Slots here would unnecessarily clear selection and rebuild Edit buttons.
    func update(
        slots: [MenuSlotPresentation],
        appearance: MenuAppearanceConfiguration
    ) {
        let slotsChanged = self.slots != slots
        let oldAppearance = appearanceConfiguration
        let appearanceChanged = oldAppearance != appearance
        let renderingAppearanceChanged = appearanceAffectsRendering(
            from: oldAppearance,
            to: appearance
        )
        guard slotsChanged || appearanceChanged else { return }

        if slotsChanged {
            self.slots = slots
            invalidateSlotPaths()
            clearSelection()
            updateRaiseTargets()
        }
        if appearanceChanged {
            if renderingAppearanceChanged {
                invalidateSlotPaths()
            }
            appearanceConfiguration = appearance
            if appearance.theme != oldAppearance.theme {
                self.appearance = appearance.appearance
            }
        }

        layout = previewLayout(for: appearanceConfiguration)
        updateFrameSize(for: layout)
        if slotsChanged {
            rebuildEditButtons()
        } else if presentationMode == .editor, allowsEditing {
            layoutEditButtons()
        }
        needsDisplay = true
    }

    /// Updates the same Menu Items while retaining hover and gesture selection.
    /// The controller routes composition changes through the normal reload.
    func refreshAvailability(slots: [MenuSlotPresentation]) {
        guard self.slots != slots else { return }
        self.slots = slots
        updateAccessibilityValue()
        needsDisplay = true
    }

    func reload(slots: [MenuSlotPresentation]) {
        self.slots = slots
        invalidateSlotPaths()
        layout = previewLayout(for: appearanceConfiguration)
        updateFrameSize(for: layout)
        clearSelection()
        updateRaiseTargets()
        rebuildEditButtons()
        needsDisplay = true
    }

    func reload(items: [MenuItemPresentation]) {
        reload(slots: items.map(MenuSlotPresentation.occupied))
    }

    func applyAppearance(_ appearance: MenuAppearanceConfiguration) {
        if appearanceAffectsRendering(from: appearanceConfiguration, to: appearance) {
            invalidateSlotPaths()
        }
        appearanceConfiguration = appearance
        editorAccentColor = appearance.accentColor
        self.appearance = appearance.appearance
        layout = previewLayout(for: appearance)
        updateFrameSize(for: layout)
        layoutEditButtons()
        needsDisplay = true
    }

    private func appearanceAffectsRendering(
        from oldAppearance: MenuAppearanceConfiguration,
        to newAppearance: MenuAppearanceConfiguration
    ) -> Bool {
        oldAppearance.theme != newAppearance.theme
            || oldAppearance.menuItemNames != newAppearance.menuItemNames
            || oldAppearance.font != newAppearance.font
            || oldAppearance.fontWeight != newAppearance.fontWeight
            || oldAppearance.fontSize != newAppearance.fontSize
    }

    private func invalidateSlotPaths() {
        menuIconImageCache.removeAll(keepingCapacity: true)
        cachedSlotPaths.removeAll(keepingCapacity: true)
    }

    /// The complete drawing and hit-testing geometry currently used by this
    /// view. Runtime Mode exposes the same contract through its presentation
    /// snapshot so Editor and Runtime can be verified at their boundary.
    var geometryLayout: RadialMenuLayout {
        layout
    }

    private func previewLayout(for appearance: MenuAppearanceConfiguration) -> RadialMenuLayout {
        let baseLayout = appearance.layout(slotCount: slots.count)
        let fittingScale = previewFittingScale(for: appearance, baseLayout: baseLayout)
        guard fittingScale != 1 else { return baseLayout }
        return RadialMenuLayout(
            itemCount: baseLayout.itemCount,
            innerRadius: baseLayout.innerRadius * fittingScale,
            outerRadius: baseLayout.outerRadius * fittingScale,
            itemCenterRadius: baseLayout.itemCenterRadius * fittingScale
        )
    }

    private func previewFittingScale(
        for appearance: MenuAppearanceConfiguration,
        baseLayout: RadialMenuLayout
    ) -> CGFloat {
        guard let previewCanvasDiameter else { return previewScale }
        if drawsAtMenuSize { return 1 }

        let minimumScale = MenuAppearanceConfiguration.menuSizeMinimumPercentage / 100
        let maximumScale = MenuAppearanceConfiguration.menuSizeMaximumPercentage / 100
        let normalizedScale = min(
            max((appearance.scale / MenuAppearanceConfiguration.mediumGeometryScale - minimumScale)
                / (maximumScale - minimumScale), 0),
            1
        )
        // Keep the complete Menu visible while retaining a monotonic visual
        // difference between ordinary and very large sizes.
        let previewFillRatio = 0.82 + 0.18 * sqrt(normalizedScale)
        let targetDiameter = previewCanvasDiameter * previewFillRatio
        let targetOuterRadius = max(
            (targetDiameter - 2 * RadialMenuLayout.defaultOverlayPadding) / 2,
            1
        )
        return min(previewScale, targetOuterRadius / baseLayout.outerRadius)
    }

    private func previewFrameSize(for layout: RadialMenuLayout) -> NSSize {
        // Runtime Mode always reserves the Alternate Ring's room: the raised
        // Slot's hint sits there too.
        let diameter = previewCanvasDiameter ?? (presentationMode == .runtime
            ? (layout.outerRadius + layout.alternateRingPadding) * 2 : layout.contentDiameter)
        return NSSize(width: diameter, height: diameter)
    }

    func setRuntimeLayout(_ fittedLayout: RadialMenuLayout) {
        guard presentationMode == .runtime else { return }
        layout = fittedLayout
        invalidateSlotPaths()
        updateFrameSize(for: layout)
        needsDisplay = true
    }

    private func updateFrameSize(for layout: RadialMenuLayout) {
        guard previewCanvasDiameter == nil else { return }
        setFrameSize(previewFrameSize(for: layout))
    }

    func selectEditorItem(at index: Int) {
        guard presentationMode == .editor,
              allowsEditing,
              dragOriginalSlots == nil,
              incomingBaseSlots == nil,
              slots.indices.contains(index),
              selectedIndex != index else { return }
        selectedIndex = index
        editorShowsSelection = true
        updateAccessibilityValue()
    }

    func updateRuntimeSelection(at point: CGPoint) {
        guard presentationMode == .runtime else { return }
        updateSelection(at: point)
    }

    func commitRuntimeSelection() {
        guard presentationMode == .runtime else { return }
        if let itemIndex = alternateRingItemIndex {
            guard let actionIndex = selectedAlternateIndex,
                  let actions = slots[itemIndex].item?.alternateActions,
                  actions.indices.contains(actionIndex), actions[actionIndex].isAvailable else { return }
            onAlternateActionSelection?(itemIndex, actions[actionIndex].actionID)
        } else if let selectedIndex {
            onPrimarySelection?(selectedIndex)
        }
    }

    /// Resolves the payload emitted by both native AppKit drags and SwiftUI's
    /// `onDrag`, which uses the standard text pasteboard type for NSString data.
    static func libraryPresetID(from pasteboard: NSPasteboard) -> String? {
        guard pasteboard.data(forType: Self.slotPasteboardType) == nil else { return nil }
        return pasteboard.string(forType: Self.libraryPresetPasteboardType)
            ?? pasteboard.string(forType: Self.textPasteboardType)
    }

    override func updateTrackingAreas() {
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
        super.updateTrackingAreas()
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if presentationMode != .runtime {
            updateHover(at: point)
        } else {
            updateSelection(at: point)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard presentationMode == .runtime else {
            guard allowsEditing else { return }
            beginEditorDrag(with: event)
            return
        }
        updateSelection(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard presentationMode == .editor else {
            updateSelection(at: convert(event.locationInWindow, from: nil))
            // The pressed key settles back halfway while the Action runs.
            pressedIndex = alternateRingItemIndex == nil ? selectedIndex : nil
            return
        }
        guard allowsEditing else {
            // A preview's key settles halfway while pressed, as at Runtime.
            updateHover(at: point)
            pressedIndex = selectedIndex
            return
        }

        updateHover(at: point)
        guard let index = slotIndex(at: point) else {
            editorMouseDownIndex = nil
            editorMouseDownIsEdit = false
            editorDragStarted = false
            return
        }
        selectEditorItem(at: index)
        onEditorSelection?(index)
        editorMouseDownIndex = index
        editorMouseDownIsEdit = isEditButtonHit(at: point, index: index)
        editorDragStarted = false
    }

    override func rightMouseDown(with event: NSEvent) {
        guard presentationMode == .runtime else {
            guard allowsEditing else { return }
            super.rightMouseDown(with: event)
            return
        }
        updateSelection(at: convert(event.locationInWindow, from: nil))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard presentationMode == .editor, allowsEditing else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        guard let index = slotIndex(at: point) else { return nil }
        updateHover(at: point)
        selectEditorItem(at: index)
        onEditorSelection?(index)
        return makeEditorContextMenu(for: index)
    }

    override func mouseExited(with event: NSEvent) {
        if presentationMode == .runtime {
            clearSelection()
        } else {
            updateHover(at: nil)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard presentationMode == .editor else {
            updateSelection(at: convert(event.locationInWindow, from: nil))
            commitRuntimeSelection()
            return
        }
        guard allowsEditing else {
            pressedIndex = nil
            return
        }
        defer {
            editorMouseDownIndex = nil
            editorMouseDownIsEdit = false
            editorDragStarted = false
        }
        guard !editorDragStarted,
              let editorMouseDownIndex,
              slots.indices.contains(editorMouseDownIndex),
              slots[editorMouseDownIndex].item != nil else { return }
        let clickedEditButton = isEditButtonHit(
            at: convert(event.locationInWindow, from: nil),
            index: editorMouseDownIndex
        )
        let shouldOpenEditor = editorMouseDownIsEdit
            || (event.clickCount >= 2 && !clickedEditButton)
        guard shouldOpenEditor else { return }
        onEditorEditRequested?(editorMouseDownIndex)
        return
    }

    override func rightMouseUp(with event: NSEvent) {
        guard presentationMode == .runtime else { return }
        updateSelection(at: convert(event.locationInWindow, from: nil))
        guard let selectedIndex else { return }
        if alternateActionMode == .alternateRing {
            openAlternateRing(for: selectedIndex)
        } else {
            onAlternateSelection?(selectedIndex)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard presentationMode == .runtime || allowsEditing else { return }
        if presentationMode == .runtime, alternateRingItemIndex != nil {
            if event.keyCode == UInt16(kVK_Escape) {
                _ = cancelAlternateRing()
                return
            }
            switch event.keyCode {
            case UInt16(kVK_LeftArrow), UInt16(kVK_UpArrow), UInt16(kVK_RightArrow), UInt16(kVK_DownArrow),
                 UInt16(kVK_Return), UInt16(kVK_ANSI_KeypadEnter), UInt16(kVK_Space):
                closeAlternateRing()
            default:
                break
            }
        }
        if presentationMode == .editor,
           event.keyCode == UInt16(kVK_ANSI_E),
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command],
           let selectedIndex,
           slots.indices.contains(selectedIndex),
           slots[selectedIndex].item != nil {
            onEditorEditRequested?(selectedIndex)
            return
        }

        switch event.keyCode {
        case UInt16(kVK_LeftArrow), UInt16(kVK_UpArrow):
            moveSelection(by: -1)
            if presentationMode == .editor, let selectedIndex { onEditorSelection?(selectedIndex) }
        case UInt16(kVK_RightArrow), UInt16(kVK_DownArrow):
            moveSelection(by: 1)
            if presentationMode == .editor, let selectedIndex { onEditorSelection?(selectedIndex) }
        case UInt16(kVK_Return), UInt16(kVK_ANSI_KeypadEnter), UInt16(kVK_Space):
            let index = selectedIndex ?? (slots.isEmpty ? nil : 0)
            guard let index else { return }
            if presentationMode == .editor {
                onEditorSelection?(index)
                if slots[index].item != nil { onEditorEditRequested?(index) }
            } else if event.modifierFlags.contains(.option) {
                if alternateActionMode == .rightClick {
                    onAlternateSelection?(index)
                }
            } else {
                onPrimarySelection?(index)
            }
        default:
            super.keyDown(with: event)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard presentationMode == .editor, allowsEditing else { return [] }
        return dropOperation(for: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard presentationMode == .editor, allowsEditing else { return [] }
        return dropOperation(for: sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        guard presentationMode == .editor, allowsEditing else { return }
        if let sender, bounds.contains(convert(sender.draggingLocation, from: nil)) { return }
        // A Slot carried out of the canvas, as to the Remove well at the
        // stage's foot, keeps its drag: as the drag's source the Menu
        // follows it to the end, where letting go off the Menu removes it.
        if draggedSlotID != nil {
            updateHover(at: nil)
            return
        }
        if incomingPreset != nil || presetDropTarget != nil {
            withdrawIncoming()
            MenuDragGhost.current?.show(label: nil)
        }
        cancelSlotMovePreview()
        updateHover(at: nil)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        // A Preset let go anywhere but a target leaves the Menu as it was.
        if !awaitsInsertedSlot, incomingPreset != nil || presetDropTarget != nil { withdrawIncoming() }
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard presentationMode == .editor, allowsEditing else { return false }
        if !isSlotDrag(sender), let presetID = Self.libraryPresetID(from: sender.draggingPasteboard) {
            return dropPreset(presetID, at: convert(sender.draggingLocation, from: nil))
        }
        guard let index = updateDropTarget(sender) else { return false }
        selectEditorItem(at: index)
        onEditorSelection?(index)
        if isSlotDrag(sender), let source = sender.draggingPasteboard.string(
            forType: Self.slotPasteboardType
        ).flatMap(UUID.init(uuidString:)) {
            _ = previewSlotMove(id: source, to: index)
            let finalIDs = editorSlots.map(\.id)
            let accepted = onSlotDrop?(finalIDs, source) ?? false
            if accepted {
                MenuDragGhost.current?.land(atScreen: finalIDs.firstIndex(of: source).flatMap(iconScreenPoint(at:)))
                finishSlotMovePreview()
            } else {
                cancelSlotMovePreview()
            }
            return accepted
        }
        return false
    }

    private func isSlotDrag(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingSource as? RadialMenuView === self
            && sender.draggingPasteboard.data(forType: Self.slotPasteboardType) != nil
    }

    private func dropOperation(for sender: NSDraggingInfo) -> NSDragOperation {
        if !isSlotDrag(sender), let presetID = Self.libraryPresetID(from: sender.draggingPasteboard) {
            if awaitsInsertedSlot { resetIncomingState(withdrawing: true) }
            let target = presetTarget(at: convert(sender.draggingLocation, from: nil))
            showPresetTarget(target, presetID: presetID)
            updateHover(at: nil)
            if let target {
                let label = presetLabel(for: target)
                MenuDragGhost.current?.show(label: label.text, tone: label.tone, compact: target != .full)
            } else {
                MenuDragGhost.current?.show(label: nil)
            }
            switch target {
            case nil, .full?: return []
            default: return .copy
            }
        }
        guard let target = updateDropTarget(sender) else { return [] }
        if isSlotDrag(sender),
           let id = sender.draggingPasteboard.string(forType: Self.slotPasteboardType).flatMap(UUID.init(uuidString:)),
           (dragOriginalSlots ?? editorSlots).contains(where: { $0.id == id }) {
            if dragRemovalArmed { return .move }
            _ = previewSlotMove(id: id, to: target)
            updateSlotDragGhost()
            return .move
        }
        return []
    }

    // MARK: Library Preset drags

    /// Where a Library Preset at `point` would go; nil off the Menu.
    func presetTarget(at point: CGPoint) -> PresetDropTarget? {
        let base = incomingBaseSlots ?? editorSlots
        let count = base.count
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let distance = hypot(point.x - centre.x, point.y - centre.y)
        if distance <= Self.hubRadius(layout) + 4 {
            if let empty = base.firstIndex(where: { $0.presentation.isEmpty }) { return .fill(empty) }
            guard allowsSlotArrangement else { return nil }
            return count < 12 ? .insert(count) : .full
        }
        guard distance <= layout.outerRadius + raise(for: layout) + 30 * Self.unit(layout) else { return nil }
        var turns = (CGFloat.pi / 2 - atan2(point.y - centre.y, point.x - centre.x)) / (2 * .pi)
        turns -= floor(turns)
        // Over the Slot opened for it, the Preset keeps that place.
        if case .insert = presetDropTarget, let index = presetIncomingIndex, editorSlots.indices.contains(index) {
            let arc = slotArc(at: index)
            var offset = turns - arc.centre
            offset -= offset.rounded()
            if abs(offset) <= arc.width / 2 { return presetDropTarget }
        }
        guard count > 0 else { return allowsSlotArrangement ? .insert(0) : nil }
        let position = turns * CGFloat(count) + 0.5
        let index = Int(floor(position)) % count
        let fraction = position - floor(position)
        if allowsSlotArrangement, count < 12 {
            if fraction < 0.2 { return .insert(index) }
            if fraction > 0.8 { return .insert(index + 1) }
        }
        return base[index].presentation.isEmpty ? .fill(index) : .replace(index)
    }

    /// What letting the Preset go does, as the label under it says.
    private func presetLabel(for target: PresetDropTarget) -> (text: String, tone: MenuDragGhost.Tone) {
        switch target {
        case .insert(let index): return (localized("Insert as Slot \(index + 1)"), .action)
        case .fill(let index): return (localized("Fill Slot \(index + 1)"), .action)
        case .replace(let index): return (localized("Replace Slot \(index + 1)"), .action)
        case .full: return (localized("The Menu is full (12 / 12)"), .blocked)
        }
    }

    /// The Slots as they are under a Preset drag's showing.
    private var incomingBaseSlots: [EditorMenuSlot]?

    /// Shows the dragged Preset where it would land: in its target Slot,
    /// raised with the accent, or in a new Slot opened for it.
    private func showPresetTarget(_ target: PresetDropTarget?, presetID: String) {
        guard target != presetDropTarget || incomingPreset?.id != presetID else { return }
        withdrawIncoming()
        guard let target else { return }
        let base = editorSlots
        incomingBaseSlots = base
        presetDropTarget = target
        let preview = presetPreview?(presetID)
        incomingPreset = (presetID, preview?.title ?? "", preview?.icon ?? .neutral)
        let shown = preview.flatMap { Self.previewSlot(title: $0.title, icon: $0.icon) }
        switch target {
        case .fill(let index), .replace(let index):
            guard slots.indices.contains(index) else { break }
            incomingOriginal = (index, slots[index])
            if let shown { slots[index] = shown }
            presetIncomingIndex = index
        case .insert(let index):
            var order = base
            order.insert(EditorMenuSlot(id: Self.insertionPlaceholderID, presentation: shown ?? .empty),
                         at: min(index, order.count))
            let selectedID = selectedIndex.flatMap { base.indices.contains($0) ? base[$0].id : nil }
            showTransientSlots(order, selecting: selectedID.flatMap { id in order.firstIndex { $0.id == id } })
            presetIncomingIndex = order.firstIndex { $0.id == Self.insertionPlaceholderID }
        case .full:
            break
        }
        invalidateSlotPaths()
        updateRaiseTargets()
        needsDisplay = true
    }

    /// Takes back what the Preset showed: the target's own Menu Item, and
    /// the opened Slot closing again.
    private func withdrawIncoming() {
        if let original = incomingOriginal, slots.indices.contains(original.index) {
            slots[original.index] = original.slot
        }
        if let base = incomingBaseSlots, editorSlots.contains(where: { $0.id == Self.insertionPlaceholderID }) {
            let selectedID = selectedIndex.flatMap { editorSlots.indices.contains($0) ? editorSlots[$0].id : nil }
            presetIncomingIndex = nil
            showTransientSlots(base, selecting: selectedID.flatMap { id in base.firstIndex { $0.id == id } })
        }
        resetIncomingState()
        invalidateSlotPaths()
        updateRaiseTargets()
        needsDisplay = true
    }

    /// The words under a dragged Preset where it would land.
    private var incomingCaption: String? {
        switch presetDropTarget {
        case .insert?: return localized("New Slot")
        case .replace?: return editorCentre.appName != nil ? localized("Override") : localized("Replace")
        case .fill?: return editorCentre.appName != nil ? localized("Override") : localized("Add")
        case .full?, nil: return nil
        }
    }

    private func resetIncomingState(withdrawing: Bool = false) {
        if withdrawing {
            awaitsInsertedSlot = false
            withdrawIncoming()
            return
        }
        presetDropTarget = nil
        incomingPreset = nil
        incomingOriginal = nil
        incomingBaseSlots = nil
        presetIncomingIndex = nil
        awaitsInsertedSlot = false
    }

    private func dropPreset(_ presetID: String, at point: CGPoint) -> Bool {
        let target = presetTarget(at: point)
        showPresetTarget(target, presetID: presetID)
        let landing = presetIncomingIndex.flatMap(iconScreenPoint(at:))
        let ghost = MenuDragGhost.current
        switch target {
        case nil, .full?:
            withdrawIncoming()
            return false
        case .insert(let index)?:
            let accepted = onPresetInsert?(presetID, index) ?? false
            if accepted {
                // The opened Slot stays until the Menu comes back with it.
                awaitsInsertedSlot = true
                ghost?.land(atScreen: landing)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    guard let self, self.awaitsInsertedSlot else { return }
                    self.resetIncomingState(withdrawing: true)
                }
            } else {
                withdrawIncoming()
            }
            return accepted
        case .fill(let index)?, .replace(let index)?:
            withdrawIncoming()
            selectEditorItem(at: index)
            onEditorSelection?(index)
            let accepted = onPresetDrop?(presetID, index) ?? false
            // A replacement is asked about first; either way it lands there.
            ghost?.land(atScreen: landing)
            return accepted
        }
    }

    /// A Library Preset's name and icon as a Slot shows them, for the drag.
    private static func previewSlot(title: String, icon: MenuItemIcon) -> MenuSlotPresentation? {
        let id = ActionID("spinnet.drag-preview") // Not localized: an identifier no Action has
        guard let configuration = try? MenuItemConfiguration(primaryActionID: id) else { return nil }
        return .occupied(MenuItemPresentation(
            configuration: configuration,
            primaryAction: MenuActionPresentation(actionID: id, title: title, availability: .available),
            alternateActions: [], defaultTitle: title, icon: icon))
    }

    /// Where the icon of the Slot at `index` is, on screen: where a drag's
    /// ghost lands.
    private func iconScreenPoint(at index: Int) -> NSPoint? {
        guard slots.indices.contains(index), let window else { return nil }
        let metrics = titleDrawingMetrics(at: index, using: layout, in: bounds)
        let rect = metrics.iconRect ?? metrics.rect
        return window.convertPoint(toScreen: convert(NSPoint(x: rect.midX, y: rect.midY), to: nil))
    }

    /// The Slot drag's ghost says what letting go does.
    private func updateSlotDragGhost() {
        guard draggedSlotID != nil, let ghost = MenuDragGhost.current else { return }
        if dragRemovalArmed {
            ghost.show(label: localized("Remove Slot"), tone: .removal, compact: true, shrinks: true)
        } else if let index = slotDragPlaceholderIndex {
            ghost.show(label: localized("Move to Slot \(index + 1)"))
        }
    }

    private func beginEditorDrag(with event: NSEvent) {
        guard !editorMouseDownIsEdit,
              !editorDragStarted,
              let sourceIndex = editorMouseDownIndex,
              slots.indices.contains(sourceIndex),
              allowsSlotArrangement,
              editorSlots.indices.contains(sourceIndex) else { return }
        editorDragStarted = true
        dragOriginalSlots = editorSlots
        draggedSlotID = editorSlots[sourceIndex].id
        let point = convert(event.locationInWindow, from: nil)
        previousDragAngle = atan2(bounds.midY - point.y, point.x - bounds.midX)
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(
            editorSlots[sourceIndex].id.uuidString,
            forType: Self.slotPasteboardType
        )
        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        // The ghost carries the Slot; the system's drag image stays empty.
        let blank = NSImage(size: NSSize(width: 1, height: 1), flipped: false) { _ in true }
        draggingItem.setDraggingFrame(NSRect(x: point.x, y: point.y, width: 1, height: 1), contents: blank)
        if let window {
            let slot = slots[sourceIndex]
            MenuDragGhost.begin(in: window, icon: MenuDragGhost.iconImage(slot.item?.icon, appearance: effectiveAppearance),
                                title: slot.item?.title ?? localized("Empty Slot"), at: NSEvent.mouseLocation)
        }
        gapBeforeRemoval = nil
        updateSlotDragGhost()
        onSlotDragPhase?(.moving)
        layoutEditButtons()
        needsDisplay = true
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    private func updateDropTarget(_ sender: NSDraggingInfo) -> Int? {
        let point = convert(sender.draggingLocation, from: nil)
        let isSlotDrag = sender.draggingSource as? RadialMenuView === self
            && sender.draggingPasteboard.data(forType: Self.slotPasteboardType) != nil
        if isSlotDrag {
            let angle = atan2(bounds.midY - point.y, point.x - bounds.midX)
            if let previousDragAngle, dragDirection == nil {
                let delta = atan2(sin(angle - previousDragAngle), cos(angle - previousDragAngle))
                if abs(delta) > 0.02 { dragDirection = delta > 0 ? .clockwise : .counterclockwise }
            }
            previousDragAngle = angle
        }
        guard let index = slotIndex(at: point) else {
            updateHover(at: nil)
            return nil
        }
        if isSlotDrag, let current = slotDragPlaceholderIndex, index != current {
            let step = 2 * CGFloat.pi / CGFloat(slots.count)
            let angle = CGFloat.pi / 2 - atan2(point.y - bounds.midY, point.x - bounds.midX)
            let centerAngle = CGFloat(current) * step
            let distance = abs(atan2(sin(angle - centerAngle), cos(angle - centerAngle)))
            // Require entering 12% of the next sector before moving the vacancy.
            if distance < step * 0.62 { return current }
        }
        updateHover(at: point)
        return index
    }

    /// The index a new Slot takes beside `target`: before it when the pointer
    /// is on its counter-clockwise half, after it otherwise.
    private func insertionIndex(beside target: Int, at point: CGPoint) -> Int {
        let step = 2 * CGFloat.pi / CGFloat(slots.count)
        let angle = CGFloat.pi / 2 - atan2(point.y - bounds.midY, point.x - bounds.midX)
        let centre = CGFloat(target) * step
        return atan2(sin(angle - centre), cos(angle - centre)) >= 0 ? target + 1 : target
    }

    private func slotIndex(at point: CGPoint) -> Int? {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        return layout.hitTest(point: point, center: center)
    }

    private func makeEditorContextMenu(for index: Int) -> NSMenu {
        contextMenuIndex = index
        let slot = slots[index]
        let menu = NSMenu(title: localized("Slot \(index + 1)"))

        let slotInfo = NSMenuItem(
            title: localized("Slot \(index + 1) — \(slot.isEmpty ? localized("Empty") : slot.title)"),
            action: nil,
            keyEquivalent: ""
        )
        slotInfo.isEnabled = false
        menu.addItem(slotInfo)

        if let item = slot.item {
            let primaryInfo = NSMenuItem(
                title: localized("Primary Action: \(item.primaryAction.displayTitle)"),
                action: nil,
                keyEquivalent: ""
            )
            primaryInfo.isEnabled = false
            menu.addItem(primaryInfo)

            for alternate in item.alternateActions {
                let alternateInfo = NSMenuItem(
                    title: localized("Alternate Action: \(alternate.displayTitle)"),
                    action: nil,
                    keyEquivalent: ""
                )
                alternateInfo.isEnabled = false
                menu.addItem(alternateInfo)
            }

            menu.addItem(.separator())
            let editItem = NSMenuItem(
                title: localized("Edit Slot…"),
                action: #selector(editContextMenuSlot(_:)),
                keyEquivalent: ""
            )
            editItem.target = self
            editItem.toolTip = localized("Choose the Slot's Actions or give the Slot a custom name")
            menu.addItem(editItem)
        } else {
            menu.addItem(.separator())
        }

        if let appOverride = slot.appOverride {
            let emptyItem = NSMenuItem(
                title: localized("Empty Slot for This App"),
                action: #selector(emptyContextMenuSlot(_:)),
                keyEquivalent: ""
            )
            emptyItem.target = self
            emptyItem.isEnabled = !slot.isEmpty
            emptyItem.toolTip = localized("Show no Menu Item in this Slot while this App is the Current App")
            menu.addItem(emptyItem)
            let resetItem = NSMenuItem(
                title: localized("Reset to Default"),
                action: #selector(resetContextMenuSlot(_:)),
                keyEquivalent: ""
            )
            resetItem.target = self
            resetItem.isEnabled = appOverride == .overridden
            resetItem.toolTip = localized("Use the default Menu's Menu Item in this Slot for this App")
            menu.addItem(resetItem)
            menu.addItem(.separator())
        }

        let slotAction = NSMenuItem(
            title: localized("Delete Slot"),
            action: #selector(deleteContextMenuSlot(_:)),
            keyEquivalent: ""
        )
        slotAction.target = self
        slotAction.isEnabled = slots.count > 1 && allowsSlotArrangement
        slotAction.toolTip = !allowsSlotArrangement
            ? localized("Slots are deleted in the default Menu")
            : slotAction.isEnabled
            ? localized("Delete this Slot after confirmation")
            : localized("A Menu must contain at least one Slot")
        menu.addItem(slotAction)
        return menu
    }

    private func rebuildEditButtons() {
        guard presentationMode == .editor, allowsEditing else { return }
        for index in Array(editButtons.keys) where !slots.indices.contains(index) {
            editButtons.removeValue(forKey: index)?.removeFromSuperview()
        }

        for index in slots.indices where editButtons[index] == nil {
            let button = RadialMenuEditButton(
                title: localized("Edit"),
                target: self,
                action: #selector(editButtonClicked(_:))
            )
            button.tag = index
            button.isBordered = false
            button.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
            button.alignment = .center
            button.setAccessibilityLabel(localized("Edit Menu Item in Slot \(index + 1)"))
            button.setAccessibilityHelp(localized("Open the configuration for this Menu Item."))
            button.toolTip = localized("Edit Menu Item")
            button.registerForDraggedTypes([
                Self.libraryPresetPasteboardType,
                Self.textPasteboardType,
                Self.slotPasteboardType
            ])
            button.contextMenuProvider = { [weak self] in
                guard let self else { return nil }
                self.selectEditorItem(at: index)
                self.onEditorSelection?(index)
                return self.makeEditorContextMenu(for: index)
            }
            button.draggingEnteredProvider = { [weak self] sender in
                self?.dropOperation(for: sender) ?? []
            }
            button.draggingUpdatedProvider = { [weak self] sender in
                self?.dropOperation(for: sender) ?? []
            }
            button.performDragProvider = { [weak self] sender in
                self?.performDragOperation(sender) ?? false
            }
            button.draggingExitedProvider = { [weak self] in
                // A Slot's own drag carries on past the canvas (see `draggingExited`).
                guard let self, self.draggedSlotID == nil, let window = self.window,
                      !self.bounds.contains(self.convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
                self.cancelSlotMovePreview()
                self.updateHover(at: nil)
            }
            addSubview(button)
            editButtons[index] = button
        }
        layoutEditButtons()
    }

    /// The Edit controls are placed from the canvas, so a canvas that arrives
    /// after them leaves every control off its Slot. SwiftUI updates a hosted
    /// view before it sizes it, which is exactly that order.
    override func setFrameSize(_ newSize: NSSize) {
        let canvasChanged = newSize != frame.size
        super.setFrameSize(newSize)
        if canvasChanged { layoutEditButtons() }
    }

    private func layoutEditButtons() {
        // An empty canvas has no Slots to place anything in, and the frames it
        // would produce are kept until something lays the controls out again.
        guard presentationMode == .editor, allowsEditing, !bounds.isEmpty else { return }
        // A canvas change can arrive between losing a Slot and rebuilding the
        // controls, so only the Slots that are still there are placed here.
        for (index, button) in editButtons where slots.indices.contains(index) {
            // Only the selected Slot carries Edit, as on the boards; Return,
            // Space or Command-E edit the focused Slot without it.
            // While anything is dragged on the Menu, no Slot shows Edit.
            button.isHidden = slots[index].item == nil || isDragUnderWay || index != selectedIndex
                || raiseValue(at: index) < 0.5
            button.frame = editorEditButtonRect(at: index)
        }
    }

    /// The hit region of the in-slot Edit button. Keeping this geometry in one
    /// place lets mouse-event fallbacks and UI tests follow the native button.
    func editorEditButtonRect(at index: Int) -> NSRect {
        guard presentationMode == .editor,
              allowsEditing,
              slots.indices.contains(index),
              slots[index].item != nil else {
            return .zero
        }
        return titleDrawingMetrics(at: index, using: layout, in: bounds).editButtonRect
    }

    private func isEditButtonHit(at point: NSPoint, index: Int) -> Bool {
        guard let button = editButtons[index] else { return false }
        return button.frame.contains(point)
    }

    @objc private func editButtonClicked(_ sender: NSButton) {
        let index = sender.tag
        guard slots.indices.contains(index), slots[index].item != nil else { return }
        selectEditorItem(at: index)
        onEditorSelection?(index)
        onEditorEditRequested?(index)
    }

    @objc private func editContextMenuSlot(_ sender: Any?) {
        guard let contextMenuIndex else { return }
        onEditorEditRequested?(contextMenuIndex)
    }

    @objc private func deleteContextMenuSlot(_ sender: Any?) {
        guard let contextMenuIndex else { return }
        onEditorSlotDeleteRequested?(contextMenuIndex)
    }

    @objc private func emptyContextMenuSlot(_ sender: Any?) {
        guard let contextMenuIndex else { return }
        onEditorSlotEmptyRequested?(contextMenuIndex)
    }

    @objc private func resetContextMenuSlot(_ sender: Any?) {
        guard let contextMenuIndex else { return }
        onEditorSlotResetRequested?(contextMenuIndex)
    }

    private func updateSelection(at point: CGPoint) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        if alternateActionMode == .alternateRing,
           hypot(point.x - center.x, point.y - center.y) > layout.outerRadius {
            let itemIndex = alternateRingItemIndex ?? selectedIndex
                ?? layout.itemIndex(inDirectionOf: point, center: center)
            if alternateRingItemIndex == nil { openAlternateRing(for: itemIndex) }
            if let itemIndex = alternateRingItemIndex,
               let actions = slots[itemIndex].item?.alternateActions,
               let ring = layout.alternateRing(itemIndex: itemIndex, actionCount: actions.count) {
                selectedAlternateIndex = ring.hitTest(point: point, center: center)
                toolTip = selectedAlternateIndex.map { actions[$0].toolTip }
                updateAccessibilityValue()
                needsDisplay = true
                return
            }
        } else {
            closeAlternateRing()
        }
        selectedIndex = layout.hitTest(point: point, center: center)
        updateAccessibilityValue()
    }

    private func openAlternateRing(for index: Int) {
        guard slots.indices.contains(index),
              let actions = slots[index].item?.alternateActions, !actions.isEmpty else { return }
        guard onPrepareAlternateRing?() != false,
              slots.indices.contains(index), let refreshedActions = slots[index].item?.alternateActions,
              !refreshedActions.isEmpty else { return }
        selectedIndex = index
        alternateRingItemIndex = index
        selectedAlternateIndex = nil
        updateAccessibilityValue()
        needsDisplay = true
    }

    @discardableResult
    func cancelAlternateRing() -> Bool {
        guard alternateRingItemIndex != nil else { return false }
        closeAlternateRing()
        return true
    }

    private func closeAlternateRing() {
        guard alternateRingItemIndex != nil else { return }
        alternateRingItemIndex = nil
        selectedAlternateIndex = nil
        toolTip = nil
        updateAccessibilityValue()
        needsDisplay = true
    }

    func containsRuntimeAction(at point: CGPoint) -> Bool {
        guard presentationMode == .runtime else { return false }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        if layout.hitTest(point: point, center: center) != nil { return true }
        guard let itemIndex = alternateRingItemIndex,
              let actions = slots[itemIndex].item?.alternateActions,
              let ring = layout.alternateRing(itemIndex: itemIndex, actionCount: actions.count) else { return false }
        return ring.hitTest(point: point, center: center) != nil
    }

    private func slotDrawingBounds(at index: Int) -> NSRect {
        var rect = slotPath(at: index, using: layout, in: bounds).bounds
            .union(menuTitleRect(at: index))
        let button = editorEditButtonRect(at: index)
        if !button.isEmpty { rect = rect.union(button) }
        // Room for the Slot rising out of the disc and its shadow.
        let margin = raise(for: layout) + 20 * layout.outerRadius / 142
        return rect.insetBy(dx: -margin, dy: -margin)
    }

    private func invalidateSlot(at index: Int?) {
        guard let index, slots.indices.contains(index) else { return }
        setNeedsDisplay(slotDrawingBounds(at: index))
        // The Hub's rim glows towards the raised Slot.
        let hub = Self.hubRadius(layout) + 16 * Self.unit(layout)
        setNeedsDisplay(NSRect(x: bounds.midX - hub, y: bounds.midY - hub, width: hub * 2, height: hub * 2))
    }

    private func updateHover(at point: CGPoint?) {
        let nextIndex = point.flatMap(slotIndex(at:))
        guard hoveredIndex != nextIndex else { return }
        let previous = hoveredIndex
        hoveredIndex = nextIndex
        invalidateSlot(at: previous)
        invalidateSlot(at: nextIndex)
        // A preview, as Appearance shows, raises the Slot under the pointer
        // and nothing else: there is nothing to edit.
        if isPreview {
            selectedIndex = nextIndex
            updateAccessibilityValue()
            return
        }
        // In Editor Mode the Slot under the pointer is the selected one, as
        // in Runtime Mode. When the pointer leaves the Slots the selection
        // settles back, but stays the keyboard's target.
        guard presentationMode == .editor, allowsEditing, NSEvent.pressedMouseButtons == 0 else { return }
        if let nextIndex {
            if nextIndex != selectedIndex {
                selectEditorItem(at: nextIndex)
                if selectedIndex == nextIndex { onEditorSelection?(nextIndex) }
            }
            if selectedIndex == nextIndex { editorShowsSelection = true }
        } else if dragOriginalSlots == nil {
            editorShowsSelection = false
        }
    }

    /// An Editor Mode Menu that only shows the Menu, as Appearance does.
    private var isPreview: Bool { presentationMode == .editor && !allowsEditing }

    /// Puts hover and the raised Slot where the pointer is now. A Menu made
    /// again, as a page switch does, otherwise shows the model's selection
    /// raised wherever the pointer is.
    private func syncHoverWithPointer() {
        guard presentationMode == .editor, let window, dragOriginalSlots == nil, incomingBaseSlots == nil else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let over = bounds.contains(point) ? slotIndex(at: point) : nil
        if hoveredIndex != over {
            updateHover(at: over == nil ? nil : point)
        }
        if allowsEditing, over == nil || over != selectedIndex { editorShowsSelection = false }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        // After SwiftUI has applied the model's selection to the new view.
        DispatchQueue.main.async { [weak self] in self?.syncHoverWithPointer() }
    }

    private func moveSelection(by offset: Int) {
        guard !slots.isEmpty else { return }
        let count = slots.count
        let current = selectedIndex ?? (offset < 0 ? 0 : count - 1)
        selectedIndex = (current + offset + count) % count
        editorShowsSelection = true
        updateAccessibilityValue()
    }

    private func updateAccessibilityValue() {
        if let itemIndex = alternateRingItemIndex, let actionIndex = selectedAlternateIndex,
           let actions = slots[itemIndex].item?.alternateActions, actions.indices.contains(actionIndex) {
            setAccessibilityValue(actions[actionIndex].accessibilityLabel)
        } else if let selectedIndex, slots.indices.contains(selectedIndex) {
            let slot = slots[selectedIndex]
            if slot.isInherited {
                setAccessibilityValue(localized("\(slot.title), from the default Menu"))
            } else if slot.appOverride == .overridden, let app = editorCentre.appName {
                setAccessibilityValue(localized("\(slot.title), only in \(app)"))
            } else {
                setAccessibilityValue(slot.title)
            }
        } else {
            setAccessibilityValue(noSelectionAccessibilityValue)
        }
    }

    private var noSelectionAccessibilityValue: String {
        presentationMode == .runtime ? localized("No Menu Item selected") : localized("No Slot selected")
    }

    /// The Editor Mode Menu sets its layer's picture itself rather than
    /// drawing into the layer: on a display with extended range AppKit
    /// rasterizes the Menu's gradients and shadows, and even one finished
    /// picture, in half floats on the main thread, about 300 ms a frame,
    /// long enough for macOS to hand an activation back to the previous
    /// App. Drawn into an 8-bit bitmap it takes about 30 ms, and the layer
    /// shows that bitmap as it is.
    override var wantsUpdateLayer: Bool { presentationMode == .editor }

    override func updateLayer() {
        onDisplay?()
        guard let layer else { return }
        guard let image = editorBitmap.image(of: self, draw: drawContents) else {
            layer.contents = nil
            return
        }
        layer.contentsScale = editorBitmap.scale
        layer.contentsGravity = .resize
        layer.contents = image
    }

    /// Off-screen renders, such as snapshots, still draw the Menu here.
    override func draw(_ dirtyRect: NSRect) {
        onDisplay?()
        drawContents(dirtyRect)
    }

    private let editorBitmap = MenuBitmap()

    private func drawContents(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(rect: dirtyRect.intersection(bounds)).addClip()
        defer { NSGraphicsContext.current?.restoreGraphicsState() }

        NSColor.clear.setFill()
        dirtyRect.fill()
        if presentationMode == .editor, let backdrop = editorBackdrop, !HostStyle.reduceTransparency,
           let context = NSGraphicsContext.current?.cgContext {
            context.saveGState()
            context.addPath(glassShape)
            context.clip()
            context.interpolationQuality = .high
            context.draw(backdrop.image, in: backdrop.rect)
            context.restoreGState()
        }
        drawMenuContents(using: layout, in: bounds, dirtyRect: dirtyRect)
        drawAlternateRing()
    }

    // MARK: - Drawing (#136, Host canvas "Menu")

    /// The Alternate Ring: an arc of keys just beyond the raised Slot, the
    /// hovered Action raised like a Slot.
    private func drawAlternateRing() {
        guard let itemIndex = alternateRingItemIndex,
              let actions = slots[itemIndex].item?.alternateActions,
              let ring = layout.alternateRing(itemIndex: itemIndex, actionCount: actions.count) else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let s = Self.unit(layout)
        let inner = Self.alternateRingVisibleInnerRadius(layout)
        let outer = ring.outerRadius
        let palette = self.palette
        let order = actions.indices.sorted { a, _ in a != selectedAlternateIndex }
        for index in order {
            let action = actions[index]
            let range = ring.angleRange(for: index)
            let hovered = index == selectedAlternateIndex && action.isAvailable
            let path = Self.keyPath(from: range.lowerBound, to: range.upperBound, inner: inner,
                                    outer: hovered ? outer + 14 * s : outer,
                                    outerCorner: (hovered ? 14 : 10) * s, innerCorner: 10 * s,
                                    gap: HostStyle.gutter * s, center: center)
            drawKey(path, raise: hovered ? 1 : 0, palette: palette)

            let mid = (range.lowerBound + range.upperBound) / 2
            let labelRadius = (inner + outer) / 2 + (hovered ? 7 * s : 0)
            let location = CGPoint(x: center.x + sin(mid) * labelRadius, y: center.y + cos(mid) * labelRadius)
            let arcWidth = labelRadius * (range.upperBound - range.lowerBound)
            let width = max(12, min(arcWidth * 0.86, 150 * s))
            let opacity: CGFloat = action.isAvailable ? 1 : 0.4
            let icon = alternateRingIcon(at: index)
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            if appearanceConfiguration.showsMenuItemNames {
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .center
                paragraph.lineBreakMode = .byTruncatingTail
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: appearanceConfiguration.titleFont(ofSize: max(9, 12 * s), weight: .semibold),
                    .foregroundColor: palette.label.withAlphaComponent(palette.label.alphaComponent * opacity),
                    .paragraphStyle: paragraph
                ]
                let text = NSAttributedString(string: action.title, attributes: attributes)
                let height = ceil(text.size().height)
                let top = icon == nil ? location.y + height / 2 : location.y - Self.alternateRingIconGap / 2
                text.draw(with: NSRect(x: location.x - width / 2, y: top - height, width: width, height: height),
                          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
            if let icon, let image = menuIconImage(for: icon) {
                let rect = appearanceConfiguration.showsMenuItemNames ? icon.rect
                    : icon.rect.offsetBy(dx: 0, dy: -(Self.alternateRingIconGap / 2 + icon.rect.height / 2))
                drawFitted(image, in: rect, fraction: opacity)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        invalidateSlotPaths()
        needsDisplay = true
        // The glass behind takes the Menu's theme.
        onGlassShapeChange?()
    }

    /// The Menu's colours, from the Menu's own theme rather than the
    /// system's, so a Light Menu stays light in a Dark session. Keys are the
    /// Host's key glass; over the Runtime Mode blur they only tint it.
    private struct MenuPalette {
        let isDark: Bool
        let keyTop: NSColor
        let keyBottom: NSColor
        let raisedTop: NSColor
        let raisedBottom: NSColor
        let label: NSColor
        let secondaryLabel: NSColor
        let hoverTint: NSColor
        let border: NSColor?
        /// On the system's glass, which is one piece under every key, each
        /// key's own edge: a rim lit from above (its alpha at the top, the
        /// sides and the foot of the Menu) and a hairline round it.
        var keyRim: [CGFloat]? = nil
        var keyHairline: NSColor? = nil

        static func make(dark: Bool, overGlass: Bool, liquid: Bool = false) -> MenuPalette {
            let key = HostGlass.key.fill(dark: dark)
            let raised = HostGlass.selectedKey.fill(dark: dark)
            // Without the blur behind them (Editor Mode), keys need more body
            // to read as glass on the stage.
            let boost: CGFloat = overGlass ? 1 : (dark ? 1.6 : 2.4)
            func boosted(_ colour: NSColor) -> NSColor {
                colour.withAlphaComponent(min(1, colour.alphaComponent * boost))
            }
            if HostStyle.reduceTransparency {
                let base = dark ? HostStyle.opaqueDark : HostStyle.opaqueLight
                let lifted = dark ? NSColor(srgbRed: 0x3A / 255.0, green: 0x3F / 255.0, blue: 0x4E / 255.0, alpha: 1)
                    : NSColor.white
                return MenuPalette(isDark: dark, keyTop: base, keyBottom: base, raisedTop: lifted, raisedBottom: lifted,
                                   label: dark ? NSColor(white: 1, alpha: 0.94) : NSColor(white: 0.07, alpha: 0.95),
                                   secondaryLabel: dark ? NSColor(white: 1, alpha: 0.62) : NSColor(white: 0.07, alpha: 0.55),
                                   hoverTint: NSColor(white: dark ? 1 : 0, alpha: 0.05),
                                   border: HostStyle.increaseContrast ? NSColor(white: dark ? 1 : 0, alpha: 0.4) : nil)
            }
            let label = dark ? NSColor(white: 1, alpha: 0.94) : NSColor(srgbRed: 0.06, green: 0.07, blue: 0.12, alpha: 0.95)
            let secondaryLabel = dark ? NSColor(white: 1, alpha: 0.62)
                : NSColor(srgbRed: 0.06, green: 0.07, blue: 0.12, alpha: 0.55)
            // The system's Liquid Glass brings its own frost. A key adds only
            // a thin veil of its theme, so names and glyphs read whatever lies
            // behind (a little more under Increase Contrast); the raised one a
            // whiter veil than its neighbours. The glass is one piece under
            // the keys and the gutters, so each key draws its own edge.
            if liquid {
                let more: CGFloat = HostStyle.increaseContrast ? 0.08 : 0
                func smoke(_ alpha: CGFloat) -> NSColor { NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: alpha + more) }
                return MenuPalette(
                    isDark: dark,
                    keyTop: dark ? smoke(0.18) : NSColor(white: 1, alpha: 0.16 + more),
                    keyBottom: dark ? smoke(0.24) : NSColor(white: 1, alpha: 0.08 + more),
                    raisedTop: NSColor(white: 1, alpha: (dark ? 0.14 : 0.34) + more),
                    raisedBottom: NSColor(white: 1, alpha: (dark ? 0.08 : 0.22) + more),
                    label: label, secondaryLabel: secondaryLabel,
                    hoverTint: NSColor(white: 1, alpha: dark ? 0.06 : 0.22),
                    border: HostStyle.increaseContrast ? NSColor(white: dark ? 1 : 0, alpha: 0.4) : nil,
                    keyRim: dark ? [0.4, 0.09, 0.18] : [0.86, 0.27, 0.54],
                    keyHairline: dark ? NSColor(white: 1, alpha: 0.12)
                        : NSColor(srgbRed: 20 / 255, green: 36 / 255, blue: 80 / 255, alpha: 0.1)
                )
            }
            // A Dark Menu without the blur (Editor Mode on the Settings
            // stage) takes the dark glass colour itself, or it would vanish
            // on a light stage.
            let editorDark = dark && !overGlass
            func darkGlass(_ value: CGFloat, _ alpha: CGFloat) -> NSColor {
                NSColor(srgbRed: value, green: value + 0.02, blue: value + 0.08, alpha: alpha)
            }
            return MenuPalette(
                isDark: dark,
                keyTop: editorDark ? darkGlass(0.2, 0.86) : boosted(key.top),
                keyBottom: editorDark ? darkGlass(0.16, 0.86) : boosted(key.bottom),
                raisedTop: editorDark ? darkGlass(0.3, 0.92) : boosted(raised.top),
                raisedBottom: editorDark ? darkGlass(0.25, 0.92) : boosted(raised.bottom),
                label: label,
                secondaryLabel: secondaryLabel,
                hoverTint: NSColor(white: 1, alpha: dark ? 0.06 : 0.22),
                border: HostStyle.increaseContrast
                    ? (dark ? NSColor(white: 1, alpha: 0.4) : NSColor(white: 0, alpha: 0.4))
                    : (overGlass ? nil : NSColor(white: dark ? 1 : 0, alpha: dark ? 0.08 : 0.05))
            )
        }
    }

    private var palette: MenuPalette {
        .make(dark: effectiveAppearance.isDark, overGlass: drawsOverGlass || editorBackdrop != nil,
              liquid: usesLiquidGlass && drawsOverGlass)
    }

    /// What lies behind an Editor Mode Menu on the Settings stage, already
    /// blurred, and where it sits in this view: the keys are glass over it,
    /// as the boards draw them with `backdrop-filter`.
    var editorBackdrop: (image: CGImage, rect: NSRect)? {
        didSet { needsDisplay = true }
    }

    /// Set when glass sits behind the keys: the Runtime Mode glass, or the
    /// stage's in Editor Mode.
    var drawsOverGlass = false {
        didSet { if drawsOverGlass != oldValue { glassDidChange() } }
    }

    /// Set when that glass is the system's Liquid Glass, whose own frost
    /// lets the keys lie on it as thin veils.
    var usesLiquidGlass = false {
        didSet { if usesLiquidGlass != oldValue { glassDidChange() } }
    }

    private func glassDidChange() {
        invalidateSlotPaths()
        needsDisplay = true
        onGlassShapeChange?()
    }

    /// Called when the shape the blur behind the Menu is cut to changes.
    var onGlassShapeChange: (() -> Void)?
    /// Called as the Menu draws, before anything else: whatever is cut to
    /// its glass shape follows it in the same frame.
    var onDisplay: (() -> Void)?

    /// The Menu's glass, in this view's coordinates: one piece under the
    /// keys, the gutters between them and the Hub, reaching out under a
    /// raised key, and the open Alternate Ring's keys on their own. The glass
    /// behind the Menu is cut to it.
    var glassShape: CGPath {
        var shape = CGPath(ellipseIn: discRect, transform: nil)
        for index in slots.indices where slotDragPlaceholderIndex != index {
            let raise = raiseValue(at: index)
            guard raise > 0.001 else { continue }
            shape = shape.union(keyPath(at: index, raise: raise, using: layout, in: bounds).menuGlassPath)
        }
        if let itemIndex = alternateRingItemIndex, let actions = slots[itemIndex].item?.alternateActions,
           let ring = layout.alternateRing(itemIndex: itemIndex, actionCount: actions.count) {
            let s = Self.unit(layout)
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            for index in actions.indices {
                let range = ring.angleRange(for: index)
                let hovered = index == selectedAlternateIndex && actions[index].isAvailable
                let key = Self.keyPath(from: range.lowerBound, to: range.upperBound,
                                       inner: Self.alternateRingVisibleInnerRadius(layout),
                                       outer: hovered ? ring.outerRadius + 14 * s : ring.outerRadius,
                                       outerCorner: (hovered ? 14 : 10) * s, innerCorner: 10 * s,
                                       gap: HostStyle.gutter * s, center: center)
                shape = shape.union(key.menuGlassPath)
            }
        }
        return shape
    }

    /// The glass's own shadow, which the Menu draws because the glass is cut
    /// to its shape: soft, outside the shape only.
    private func drawGlassShadow(_ shape: CGPath, in context: CGContext, dark: Bool) {
        let s = Self.unit(layout)
        context.saveGState()
        context.addRect(bounds.insetBy(dx: -200, dy: -200))
        context.addPath(shape)
        context.clip(using: .evenOdd)
        for (y, blur, alpha) in [(CGFloat(8), CGFloat(22), CGFloat(dark ? 0.4 : 0.16)), (1, 3, dark ? 0.3 : 0.1)] {
            let colour = NSColor(srgbRed: 20 / 255, green: 40 / 255, blue: 90 / 255, alpha: 1)
                .blended(withFraction: dark ? 1 : 0, of: .black)?.withAlphaComponent(alpha) ?? .black
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -y * s), blur: blur * s, color: colour.cgColor)
            context.addPath(shape)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            context.restoreGState()
        }
        context.restoreGState()
    }

    /// A rim `width` wide just inside `shape`, lit from above across `span`:
    /// `alphas` at its top, along its sides (from 55% of the way down) and at
    /// its foot.
    private func drawGlassRim(_ shape: CGPath, in context: CGContext, width: CGFloat, across span: CGRect,
                              alphas: [CGFloat]) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let rim = CGGradient(colorsSpace: space,
                                   colors: alphas.map { CGColor(colorSpace: space, components: [1, 1, 1, $0])! } as CFArray,
                                   locations: [0, 0.55, 1]) else { return }
        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.addPath(shape)
        context.setLineWidth(width * 2)
        context.replacePathWithStrokedPath()
        context.clip()
        context.drawLinearGradient(rim, start: CGPoint(x: span.midX, y: span.maxY), end: CGPoint(x: span.midX, y: span.minY),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }

    /// Where the keys start: under the Hub's edge when the Hub is an opaque
    /// cap; when it is glass, a gutter beyond it, so no key shows through it
    /// and the two never touch.
    private func keyInnerRadius(_ menuLayout: RadialMenuLayout) -> CGFloat {
        hubIsGlass ? Self.hubRadius(menuLayout) + HostStyle.gutter * Self.unit(menuLayout) : menuLayout.innerRadius
    }

    /// The disc the Menu's keys fill, in this view's coordinates.
    var discRect: NSRect {
        NSRect(x: bounds.midX - layout.outerRadius, y: bounds.midY - layout.outerRadius,
               width: layout.outerRadius * 2, height: layout.outerRadius * 2)
    }

    /// Points per canvas point at Medium: the canvas draws the Menu with an
    /// outer radius of 213.
    private static func unit(_ menuLayout: RadialMenuLayout) -> CGFloat { menuLayout.outerRadius / 213 }

    /// The Hub's radius: 63 of 213 at Medium, over the keys' inner edge (57).
    static func hubRadius(_ menuLayout: RadialMenuLayout) -> CGFloat { menuLayout.outerRadius * 63 / 213 }

    /// The Alternate Ring starts just beyond the raised Slot (241 of 213).
    private static func alternateRingVisibleInnerRadius(_ menuLayout: RadialMenuLayout) -> CGFloat {
        menuLayout.outerRadius * 241 / 213
    }

    /// How far a fully raised Slot reaches past the rim: 8% of the radius.
    private func raise(for menuLayout: RadialMenuLayout) -> CGFloat {
        menuLayout.outerRadius * 18 / 213
    }

    // MARK: Raise and settle

    /// Each Slot's rise, 0 at rest and 1 raised, moved by the Host's
    /// springs: a key rises under the pointer and settles halfway when
    /// pressed.
    private var raiseSprings: [Int: HostSpring] = [:]
    private var raiseTimer: Timer?
    private var lastRaiseStep: TimeInterval = 0
    /// The Slot being pressed in Runtime Mode.
    private var pressedIndex: Int? {
        didSet { if pressedIndex != oldValue { updateRaiseTargets() } }
    }

    private func raiseTarget(at index: Int) -> CGFloat {
        if index == presetIncomingIndex { return 1 }
        if index == pressedIndex { return 0.5 }
        return isRaised(index) ? 1 : 0
    }

    func raiseValue(at index: Int) -> CGFloat {
        raiseSprings[index]?.value ?? raiseTarget(at: index)
    }

    /// Moves every Slot's spring towards its target. Off screen, as when a
    /// test or the snapshot renderer draws the Menu, values jump.
    private func updateRaiseTargets() {
        let animates = window?.isVisible == true
        for index in slots.indices {
            let target = raiseTarget(at: index)
            var spring = raiseSprings[index] ?? HostSpring(target, motion: .raise)
            if spring.target != target {
                spring.motion = target < spring.value ? .settle : .raise
                spring.target = target
            }
            if !animates { spring.reset(to: target) }
            raiseSprings[index] = spring
        }
        raiseSprings = raiseSprings.filter { slots.indices.contains($0.key) }
        if raiseSprings.values.contains(where: { !$0.isSettled }) {
            startRaiseTimer()
        } else {
            onGlassShapeChange?()
        }
        // A raised key carries its title, and the Edit control under it.
        layoutEditButtons()
        needsDisplay = true
    }

    private func startRaiseTimer() {
        guard raiseTimer == nil else { return }
        lastRaiseStep = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let now = ProcessInfo.processInfo.systemUptime
            let dt = CGFloat(min(1 / 30, max(0, now - self.lastRaiseStep)))
            self.lastRaiseStep = now
            var moving = false
            for (index, var spring) in self.raiseSprings {
                spring.step(dt)
                moving = moving || !spring.isSettled
                self.raiseSprings[index] = spring
            }
            self.onGlassShapeChange?()
            self.layoutEditButtons()
            self.needsDisplay = true
            if !moving {
                timer.invalidate()
                self.raiseTimer = nil
            }
        }
        raiseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    // MARK: Keys

    private func drawMenuContents(
        using menuLayout: RadialMenuLayout,
        in canvas: NSRect,
        dirtyRect: NSRect
    ) {
        let palette = self.palette
        var resting: [Int] = []
        var lifted: [(index: Int, raise: CGFloat)] = []
        for index in slots.indices {
            if slotDragPlaceholderIndex == index {
                // Where the dragged Slot would go: a gap outlined in white,
                // the stage showing through, nothing in it.
                let path = keyPath(at: index, raise: 0, using: menuLayout, in: canvas)
                NSColor(white: 1, alpha: palette.isDark ? 0.04 : 0.12).setFill()
                path.fill()
                NSColor(white: 1, alpha: palette.isDark ? 0.42 : 0.95).setStroke()
                path.lineWidth = 1
                path.setLineDash([5, 4], count: 2, phase: 0)
                path.stroke()
                continue
            }
            let raise = raiseValue(at: index)
            if raise > 0.001 { lifted.append((index, raise)) } else { resting.append(index) }
        }
        // The glass is one piece under the keys and the gutters between them.
        let glass = hubIsGlass ? glassShape : nil
        let context = NSGraphicsContext.current?.cgContext
        if let glass, let context { drawGlassShadow(glass, in: context, dark: palette.isDark) }
        for index in resting where slotDrawingBounds(at: index).intersects(dirtyRect) {
            drawKey(at: index, raise: 0, using: menuLayout, in: canvas, palette: palette)
        }
        // Raised keys last, the highest on top: nothing is drawn beneath a
        // raised key but the glass.
        for entry in lifted.sorted(by: { $0.raise < $1.raise }) {
            drawKey(at: entry.index, raise: entry.raise, using: menuLayout, in: canvas, palette: palette)
        }
        // The Slot a dragged Preset would land in, ringed in the accent.
        if let index = presetIncomingIndex, slots.indices.contains(index) {
            let path = keyPath(at: index, raise: raiseValue(at: index), using: menuLayout, in: canvas)
            editorAccentColor.withAlphaComponent(palette.isDark ? 0.24 : 0.06).setFill()
            path.fill()
            editorAccentColor.setStroke()
            path.lineWidth = 2
            path.stroke()
        }
        for index in resting + lifted.sorted(by: { $0.raise < $1.raise }).map(\.index)
            where slotDrawingBounds(at: index).intersects(dirtyRect) {
            drawSlotLabel(at: index, using: menuLayout, in: canvas)
        }

        drawHub(using: menuLayout, in: canvas)
        drawHubLabel(using: menuLayout, in: canvas)
        drawActionHint(using: menuLayout, in: canvas)
    }

    /// The focused Slot rises out of the ring: the Slot under the pointer in
    /// Runtime Mode, the focused one in Editor Mode.
    private func isRaised(_ index: Int) -> Bool {
        guard selectedIndex == index else { return false }
        return presentationMode != .editor || !allowsEditing || editorShowsSelection
    }

    private func drawKey(at index: Int, raise: CGFloat, using menuLayout: RadialMenuLayout, in canvas: NSRect,
                         palette: MenuPalette) {
        let slot = slots[index]
        let path = keyPath(at: index, raise: raise, using: menuLayout, in: canvas)
        drawKey(path, raise: raise, palette: palette)
        if presentationMode == .editor, hoveredIndex == index, raise < 0.5 {
            palette.hoverTint.setFill()
            path.fill()
        }
        // The selected Slot reads by rising onto the whiter raised glass, as
        // on the Menu Editor board; it takes no accent tint.
        if slot.isEmpty, presentationMode == .editor {
            let s = Self.unit(menuLayout)
            let inset = keyPath(at: index, raise: raise, using: menuLayout, in: canvas, inset: 6 * s)
            (hoveredIndex == index || selectedIndex == index ? editorAccentColor.withAlphaComponent(0.7)
                : palette.secondaryLabel.withAlphaComponent(0.4)).setStroke()
            inset.lineWidth = 1
            inset.setLineDash([5, 4], count: 2, phase: 0)
            inset.stroke()
        }
    }

    /// Fills `path` with key glass, between the resting and the raised
    /// material by `raise`, with the raised key's shadow falling outside the
    /// key only.
    private func drawKey(_ path: NSBezierPath, raise: CGFloat, palette: MenuPalette) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if raise > 0.001 {
            let s = Self.unit(layout)
            NSGraphicsContext.saveGraphicsState()
            // Clip to everything outside the key, so its own glass stays clear.
            let outside = NSBezierPath(rect: bounds.insetBy(dx: -200, dy: -200))
            outside.append(path)
            outside.windingRule = .evenOdd
            outside.addClip()
            for shadow in HostGlass.selectedKey.shadows(dark: palette.isDark) {
                let castShadow = NSShadow()
                // The Menu's raised key lies lighter than a selected key elsewhere.
                castShadow.shadowColor = shadow.color.withAlphaComponent(shadow.color.alphaComponent * raise * 0.7)
                castShadow.shadowBlurRadius = shadow.blur / 2 * s * 2
                castShadow.shadowOffset = NSSize(width: 0, height: -shadow.y * s)
                NSGraphicsContext.saveGraphicsState()
                castShadow.set()
                NSColor.black.setFill()
                path.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        let top = palette.keyTop.blended(withFraction: raise, of: palette.raisedTop) ?? palette.keyTop
        let bottom = palette.keyBottom.blended(withFraction: raise, of: palette.raisedBottom) ?? palette.keyBottom
        context.saveGState()
        NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: -90)
        context.restoreGState()
        if let rim = palette.keyRim {
            drawGlassRim(path.menuGlassPath, in: context, width: 1, across: discRect, alphas: rim)
        }
        if let hairline = palette.keyHairline {
            hairline.setStroke()
            path.lineWidth = 0.5
            path.stroke()
        }
        if let border = palette.border {
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    /// A Slot's key at `raise`: its angular range minus the gutter, the
    /// outer radius and outer corner growing as it rises.
    private func keyPath(at index: Int, raise: CGFloat, using menuLayout: RadialMenuLayout, in canvas: NSRect,
                         inset: CGFloat = 0) -> NSBezierPath {
        let s = Self.unit(menuLayout)
        let arc = slotArc(at: index)
        let center = CGPoint(x: canvas.midX, y: canvas.midY)
        let outer = menuLayout.outerRadius + raise * self.raise(for: menuLayout)
        return Self.keyPath(from: (arc.centre - arc.width / 2) * 2 * .pi, to: (arc.centre + arc.width / 2) * 2 * .pi,
                            inner: keyInnerRadius(menuLayout) + inset, outer: outer - inset,
                            outerCorner: (HostStyle.Radius.key + 6 * raise) * s,
                            innerCorner: HostStyle.Radius.keyInner * s,
                            gap: HostStyle.gutter * s + inset * 2, center: center)
    }

    /// A key: the ring between `inner` and `outer` from angle `a0` to `a1`
    /// (radians, clockwise from 12 o'clock), its straight edges kept `gap`
    /// apart from its neighbours' all the way along, its corners rounded.
    /// The construction is the Host canvas's.
    static func keyPath(from a0: CGFloat, to a1: CGFloat, inner rIn: CGFloat, outer rOut: CGFloat,
                        outerCorner: CGFloat, innerCorner: CGFloat, gap: CGFloat, center c: CGPoint) -> NSBezierPath {
        let path = NSBezierPath()
        if a1 - a0 >= 2 * .pi - 0.0001 {
            path.appendOval(in: NSRect(x: c.x - rOut, y: c.y - rOut, width: rOut * 2, height: rOut * 2))
            path.appendOval(in: NSRect(x: c.x - rIn, y: c.y - rIn, width: rIn * 2, height: rIn * 2))
            path.windingRule = .evenOdd
            return path
        }
        let depth = max(rOut - rIn, 1)
        let kO = max(0, min(outerCorner, depth / 2 - 0.5))
        let kI = max(0, min(innerCorner, depth / 2 - 0.5))
        let d = gap / 2
        let ro = rOut - kO, ri = rIn + kI
        let halfSpan = (a1 - a0) / 2
        let so = min(asin(min(1, (d + kO) / max(ro, 0.001))), halfSpan * 0.95)
        let si = min(asin(min(1, (d + kI) / max(ri, 0.001))), halfSpan * 0.95)
        func point(_ r: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: c.x + r * sin(a), y: c.y + r * cos(a)) }
        func outward(_ a: CGFloat) -> CGVector { CGVector(dx: sin(a), dy: cos(a)) }
        func clockwise(_ a: CGFloat) -> CGVector { CGVector(dx: cos(a), dy: -sin(a)) }
        func degrees(_ v: CGVector) -> CGFloat { atan2(v.dy, v.dx) * 180 / .pi }
        func negated(_ v: CGVector) -> CGVector { CGVector(dx: -v.dx, dy: -v.dy) }
        func plus(_ p: CGPoint, _ v: CGVector, _ k: CGFloat) -> CGPoint { CGPoint(x: p.x + v.dx * k, y: p.y + v.dy * k) }
        func appKit(_ a: CGFloat) -> CGFloat { 90 - a * 180 / .pi }

        let ao0 = a0 + so, ao1 = a1 - so, ai0 = a0 + si, ai1 = a1 - si
        let co0 = point(ro, ao0), co1 = point(ro, ao1), ci0 = point(ri, ai0), ci1 = point(ri, ai1)
        path.move(to: point(rOut, ao0))
        path.appendArc(withCenter: c, radius: rOut, startAngle: appKit(ao0), endAngle: appKit(ao1), clockwise: true)
        if kO > 0 {
            path.appendArc(withCenter: co1, radius: kO, startAngle: degrees(outward(ao1)),
                           endAngle: degrees(clockwise(a1)), clockwise: true)
        }
        path.line(to: plus(ci1, clockwise(a1), kI))
        if kI > 0 {
            path.appendArc(withCenter: ci1, radius: kI, startAngle: degrees(clockwise(a1)),
                           endAngle: degrees(negated(outward(ai1))), clockwise: true)
        }
        path.appendArc(withCenter: c, radius: rIn, startAngle: appKit(ai1), endAngle: appKit(ai0), clockwise: false)
        if kI > 0 {
            path.appendArc(withCenter: ci0, radius: kI, startAngle: degrees(negated(outward(ai0))),
                           endAngle: degrees(negated(clockwise(a0))), clockwise: true)
        }
        path.line(to: plus(co0, negated(clockwise(a0)), kO))
        if kO > 0 {
            path.appendArc(withCenter: co0, radius: kO, startAngle: degrees(negated(clockwise(a0))),
                           endAngle: degrees(outward(ao0)), clockwise: true)
        }
        path.close()
        return path
    }

    /// One Slot on its own, raised, as the image a drag lifts.
    private func drawSlot(at index: Int, using menuLayout: RadialMenuLayout, in canvas: NSRect) {
        drawKey(at: index, raise: 1, using: menuLayout, in: canvas, palette: palette)
        drawSlotLabel(at: index, using: menuLayout, in: canvas)
    }

    // MARK: Hub

    /// The Hub: an opaque cap on top of every Slot, filled with the shown
    /// icon's own background and carrying only its subject, so the two read
    /// as one piece. Spinnet's own subject on its blue by default.
    private func drawHub(using menuLayout: RadialMenuLayout, in canvas: NSRect) {
        let center = CGPoint(x: canvas.midX, y: canvas.midY)
        let radius = Self.hubRadius(menuLayout)
        let s = Self.unit(menuLayout)
        let circle = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                                 width: radius * 2, height: radius * 2))
        let palette = self.palette
        let cap = hubCap
        let glass = hubIsGlass
        // The Hub casts these, outside the cap only, so its edge carries no
        // dark fringe; a Hub of glass, lying on the Menu's glass, half as
        // deep.
        NSGraphicsContext.saveGraphicsState()
        let outside = NSBezierPath(rect: bounds.insetBy(dx: -200, dy: -200))
        outside.append(circle)
        outside.windingRule = .evenOdd
        outside.addClip()
        let weight: CGFloat = glass ? 0.5 : 1
        for (y, blur, alpha) in [(CGFloat(10), CGFloat(24), CGFloat(palette.isDark ? 0.5 : 0.26)),
                                 (2, 5, palette.isDark ? 0.36 : 0.18)] {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(srgbRed: 20 / 255, green: 40 / 255, blue: 90 / 255, alpha: 1)
                .blended(withFraction: palette.isDark ? 1 : 0, of: .black)?.withAlphaComponent(alpha * weight)
            shadow.shadowBlurRadius = blur * s
            shadow.shadowOffset = NSSize(width: 0, height: -y * s)
            NSGraphicsContext.saveGraphicsState()
            shadow.set()
            NSColor.black.setFill()
            circle.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        circle.addClip()
        let square = NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        drawCap(cap, in: context, square: square, fillOpacity: glass ? hubGlassLook.depth : 1)
        context.restoreGState()
        // A Hub of glass has a rim of its own, bright where it faces up.
        if glass {
            drawGlassRim(CGPath(ellipseIn: square, transform: nil), in: context, width: 1.4, across: square,
                         alphas: palette.isDark ? [0.55, 0.12, 0.3] : [0.85, 0.2, 0.45])
        }
        if let border = palette.border, HostStyle.increaseContrast {
            border.setStroke()
            circle.lineWidth = 1
            circle.stroke()
        }
    }

    // MARK: Hub glass

    /// The cap's fill and subject in `square`, as the Hub draws them. A Hub
    /// of glass lays its fill on the Menu's glass at `fillOpacity`, glazed
    /// like a dome lit from above, and its subject carries a soft shadow to
    /// stand on the glass.
    private func drawCap(_ cap: HubCap?, in context: CGContext, square: CGRect, fillOpacity: CGFloat = 1) {
        let center = CGPoint(x: square.midX, y: square.midY)
        let radius = square.width / 2
        let glass = fillOpacity < 1
        context.saveGState()
        context.setAlpha(fillOpacity)
        defer { context.restoreGState() }
        // A whole icon sits on the neutral cap; its own fill would ring it.
        switch cap?.isWholeBody == true ? nil : cap?.fill {
        case .solid(let colour)?:
            context.setFillColor(colour)
            context.fill(square)
        case .linear(let stops, let start, let end)?:
            let colours = stops.map(\.color) as CFArray
            let locations = stops.map(\.location)
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colours,
                                         locations: locations) {
                // Unit-square points, origin top-left, y down.
                func map(_ p: CGPoint) -> CGPoint { CGPoint(x: square.minX + p.x * square.width,
                                                            y: square.maxY - p.y * square.height) }
                context.drawLinearGradient(gradient, start: map(start), end: map(end),
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        case nil:
            context.setFillColor((palette.isDark ? HostStyle.opaqueDark : HostStyle.opaqueLight).cgColor)
            context.fill(square)
        }
        context.setAlpha(1)
        if glass, let space = CGColorSpace(name: CGColorSpace.sRGB) {
            // The dome: bright at the top, clear by the middle, a little
            // shade at the foot.
            let white = { (alpha: CGFloat) in CGColor(colorSpace: space, components: [1, 1, 1, alpha])! }
            if let gloss = CGGradient(colorsSpace: space, colors: [white(0.26), white(0.03), white(0)] as CFArray,
                                      locations: [0, 0.42, 1]) {
                context.drawLinearGradient(gloss, start: CGPoint(x: center.x, y: square.maxY),
                                           end: CGPoint(x: center.x, y: square.minY), options: [])
            }
            if let shade = CGGradient(colorsSpace: space,
                                      colors: [CGColor(colorSpace: space, components: [0, 0, 0, 0])!,
                                               CGColor(colorSpace: space, components: [0, 0, 0, palette.isDark ? 0.22 : 0.12])!] as CFArray,
                                      locations: [0, 1]) {
                context.drawRadialGradient(shade, startCenter: CGPoint(x: center.x, y: center.y - radius * 0.2),
                                           startRadius: radius * 0.6, endCenter: center, endRadius: radius, options: [])
            }
        }
        if let cap {
            context.interpolationQuality = .high
            if glass {
                context.setShadow(offset: CGSize(width: 0, height: -radius / 40), blur: radius / 14,
                                  color: NSColor(white: 0, alpha: 0.28).cgColor)
            }
            let whole = radius * 2 * HubCap.wholeBodyScale
            let subjectRect = cap.isWholeBody ? NSRect(x: center.x - whole / 2, y: center.y - whole / 2, width: whole, height: whole)
                : cap.fillsCap ? square : Self.hubSubjectRect(radius: radius, center: center, fallback: cap.isFallback)
            context.draw(cap.subject, in: subjectRect)
        }
    }

    /// The Hub is glass whenever glass lies behind the Menu: the icon's fill
    /// laid on the Menu's glass, the subject on top. Under Reduce
    /// Transparency, or with no glass behind, it is the opaque cap.
    private var hubIsGlass: Bool { drawsOverGlass && !HostStyle.reduceTransparency }

    /// How the Hub's glass looks for the cap it shows: how thickly the cap's
    /// fill lies on it (thicker under a subject lighter than the fill, such
    /// as a white logo on indigo, than under a darker one, such as a black
    /// note on grey), and the cap's main hue, which the Menu's glyphs lean
    /// towards.
    struct HubGlassLook {
        var depth: CGFloat
        var sourceHue: CGFloat?
    }

    private var hubGlassLookCache: (subject: CGImage?, dark: Bool, look: HubGlassLook)?

    var hubGlassLook: HubGlassLook {
        let cap = hubCap
        let dark = palette.isDark
        if let cached = hubGlassLookCache, cached.subject === cap?.subject, cached.dark == dark { return cached.look }
        let look = Self.glassLook(for: cap, dark: dark, edges: sampleEdgeColours(of: cap))
        hubGlassLookCache = (cap?.subject, dark, look)
        return look
    }

    static func glassLook(for cap: HubCap?, dark: Bool, edges: [NSColor]) -> HubGlassLook {
        let sourceHue = MenuColourTone.sourceHue(of: edges)
        // A whole icon sits on neutral glass, as it sits on the neutral cap.
        guard let cap, !cap.isWholeBody, let tint = Self.averageColour(of: cap.fill) else {
            return HubGlassLook(depth: 0, sourceHue: sourceHue)
        }
        let subject = Self.meanLuminance(of: cap.subject), fill = Self.luminance(of: tint)
        return HubGlassLook(depth: Self.hubTintDepth(subject: subject, fill: fill, dark: dark), sourceHue: sourceHue)
    }

    /// How thickly the fill lies on the Hub's glass: thick enough that a
    /// solid colour reads as that colour, thicker under a subject lighter
    /// than the fill, and thick enough that the subject keeps 3:1 against
    /// the glass whatever lies behind it. The glass is taken as the fill
    /// mixed over the brightest desktop (luminance 0.94) for a light subject,
    /// the darkest (0.04) for a dark one; past 0.94 it would stop reading as
    /// glass.
    static func hubTintDepth(subject: CGFloat, fill: CGFloat, dark: Bool) -> CGFloat {
        let lighter = subject > fill
        let base: CGFloat = lighter ? 0.85 : (dark ? 0.72 : 0.65)
        let behind: CGFloat = lighter ? 0.94 : 0.04
        let target = lighter ? (subject + 0.05) / 3 - 0.05 : 3 * (subject + 0.05) - 0.05
        let short = lighter ? behind > target : behind < target
        // A subject that stands under 3:1 even on its own fill (a pale logo
        // on a pale fill) gains nothing from thicker glass.
        let reachable = (max(subject, fill) + 0.05) / (min(subject, fill) + 0.05) >= 3
        guard short, reachable, abs(behind - fill) > 0.01 else { return base }
        return min(0.94, max(base, (behind - target) / (behind - fill)))
    }

    /// The colour a fill averages to: a gradient's stops, evenly weighed.
    private static func averageColour(of fill: HubCap.Fill) -> NSColor? {
        let colours: [CGColor]
        switch fill {
        case .solid(let colour): colours = [colour]
        case .linear(let stops, _, _): colours = stops.map(\.color)
        }
        let components = colours.compactMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
        guard !components.isEmpty else { return nil }
        let count = CGFloat(components.count)
        return NSColor(srgbRed: components.map(\.redComponent).reduce(0, +) / count,
                       green: components.map(\.greenComponent).reduce(0, +) / count,
                       blue: components.map(\.blueComponent).reduce(0, +) / count, alpha: 1)
    }

    /// Relative luminance, as WCAG measures contrast.
    private static func luminance(of colour: NSColor) -> CGFloat {
        guard let rgb = colour.usingColorSpace(.sRGB) else { return 0 }
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }

    /// The subject's luminance over its opaque pixels, so soft edges and
    /// cast shadows in the icon do not pull it.
    private static func meanLuminance(of image: CGImage) -> CGFloat {
        let size = 32
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        let pixels = data.bindMemory(to: UInt8.self, capacity: size * size * 4)
        var total: CGFloat = 0, count: CGFloat = 0
        for offset in stride(from: 0, to: size * size * 4, by: 4) {
            let alpha = CGFloat(pixels[offset + 3]) / 255
            guard alpha >= 0.5 else { continue }
            let colour = NSColor(srgbRed: CGFloat(pixels[offset]) / 255 / alpha, green: CGFloat(pixels[offset + 1]) / 255 / alpha,
                                 blue: CGFloat(pixels[offset + 2]) / 255 / alpha, alpha: 1)
            total += luminance(of: colour)
            count += 1
        }
        return count > 0 ? total / count : 0
    }

    private static let hubEdgeSamples = 36

    /// Draws the cap small and averages a band just inside its edge in each
    /// direction, every 10 degrees counterclockwise from 3 o'clock.
    private func sampleEdgeColours(of cap: HubCap?) -> [NSColor] {
        let size = 64
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        let square = CGRect(x: 0, y: 0, width: size, height: size)
        context.addEllipse(in: square)
        context.clip()
        drawCap(cap, in: context, square: square)
        guard let data = context.data else { return [] }
        let pixels = data.bindMemory(to: UInt8.self, capacity: size * size * 4)
        let radius = CGFloat(size) / 2
        return (0..<Self.hubEdgeSamples).map { sample in
            var total = SIMD3<Double>(0, 0, 0)
            var count: Double = 0
            let middle = CGFloat(sample) / CGFloat(Self.hubEdgeSamples) * 2 * .pi
            for spread in stride(from: -0.08, through: 0.08, by: 0.04) {
                for depth in stride(from: 0.62, through: 0.9, by: 0.07) {
                    let angle = middle + CGFloat(spread)
                    // The bitmap's rows run from the top; angles run up.
                    let x = Int(radius + cos(angle) * radius * CGFloat(depth))
                    let y = Int(radius - sin(angle) * radius * CGFloat(depth))
                    guard (0..<size).contains(x), (0..<size).contains(y) else { continue }
                    let offset = (y * size + x) * 4
                    let alpha = Double(pixels[offset + 3]) / 255
                    guard alpha > 0.5 else { continue }
                    total += SIMD3(Double(pixels[offset]), Double(pixels[offset + 1]), Double(pixels[offset + 2])) / (255 * alpha)
                    count += 1
                }
            }
            guard count > 0 else { return NSColor.white }
            return NSColor(srgbRed: CGFloat(total.x / count), green: CGFloat(total.y / count),
                           blue: CGFloat(total.z / count), alpha: 1)
        }
    }

    /// The square the Hub's subject is drawn in: 1.4 times the Hub's radius,
    /// as the subject comes in its icon's full square. A fallback cap shows
    /// the whole icon a little smaller, inside the circle.
    private static func hubSubjectRect(radius: CGFloat, center: CGPoint, fallback: Bool) -> NSRect {
        let side = (fallback ? 1.25 : 1.4) * radius
        return NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    private static let capCache = HubCapCache()
    private static var spinnetCap: HubCap? = HubCapExtractor.spinnet()
    private var editorCapSource: (image: NSImage, cap: HubCap)?

    /// The cap the Hub shows: the Current App's (Runtime Mode) or the
    /// edited App's (Editor Mode), else Spinnet's own.
    private var hubCap: HubCap? {
        switch presentationMode {
        case .runtime:
            guard let app = currentApp, let icon = currentAppIcon else { return Self.spinnetCap }
            let key = app.bundleIdentifier ?? "pid-\(app.identity.processIdentifier)" // Not localized: a cache key
            return Self.capCache.cap(forBundleIdentifier: key) { Self.cgImage(icon) } ?? Self.spinnetCap
        case .editor:
            guard editorCentre.appName != nil else { return Self.spinnetCap }
            guard let icon = editorCentre.icon else { return nil }
            if let source = editorCapSource, source.image === icon { return source.cap }
            guard let image = Self.cgImage(icon) else { return nil }
            let cap = HubCapExtractor.cap(for: image)
            editorCapSource = (icon, cap)
            return cap
        }
    }

    private static func cgImage(_ image: NSImage) -> CGImage? {
        var rect = NSRect(x: 0, y: 0, width: 512, height: 512)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    // MARK: App Override tags

    /// While an App's App Overrides are edited: "Default" on a Slot that
    /// follows the default Menu, "Empty in <App>" on one the App empties.
    private func appOverrideTag(for slot: MenuSlotPresentation) -> String? {
        guard presentationMode == .editor, let app = editorCentre.appName else { return nil }
        if slot.isInherited { return localized("Default") }
        if slot.appOverride == .overridden, slot.isEmpty { return localized("Empty in \(app)") }
        return nil
    }

    /// The tag's line under the title, as the App Override board sets it:
    /// small bold secondary text, no chip.
    private static func tagFont(_ menuLayout: RadialMenuLayout) -> NSFont {
        NSFont.systemFont(ofSize: max(9, 10.5 * unit(menuLayout)), weight: .bold)
    }

    private static func tagHeight(_ menuLayout: RadialMenuLayout) -> CGFloat {
        ceil(("Default" as NSString).size(withAttributes: [.font: tagFont(menuLayout)]).height) + 1 // Not localized: measures a line
    }

    private func drawTag(_ tag: String, under rect: CGRect, using menuLayout: RadialMenuLayout, palette: MenuPalette) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.tagFont(menuLayout),
            .foregroundColor: palette.secondaryLabel
        ]
        let text = tag as NSString
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.minY - size.height - 1), withAttributes: attributes)
    }

    /// An overridden Slot wears the edited App's icon at its own icon's
    /// corner, as on the App Override board.
    private func drawAppBadge(on iconRect: NSRect, using menuLayout: RadialMenuLayout) {
        guard let icon = editorCentre.icon else { return }
        let side = 15 * Self.unit(menuLayout)
        let badge = NSRect(x: iconRect.maxX - side * 0.55, y: iconRect.maxY - side * 0.6, width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.2)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        icon.draw(in: badge, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Action hint

    /// The raised Slot's Primary Action, named in a chip beyond the key, in
    /// Runtime Mode while no Alternate Ring is open.
    private func drawActionHint(using menuLayout: RadialMenuLayout, in canvas: NSRect) {
        let isEditor = presentationMode == .editor && allowsEditing
        guard presentationMode == .runtime || isEditor, alternateRingItemIndex == nil, !isDragUnderWay,
              let index = selectedIndex, slots.indices.contains(index), let item = slots[index].item else { return }
        // At runtime the hint waits until the pointer rests on the Slot.
        let lift = isEditor ? raiseValue(at: index) : min(raiseValue(at: index), hintIndex == index ? hintOpacity : 0)
        guard lift > 0.01 else { return }
        let s = Self.unit(menuLayout)
        let palette = self.palette
        // In Editor Mode the chip also counts the Alternate Actions, as the
        // Menu Editor board shows it: "Capture Area · 2 Alternate Actions".
        let text = NSMutableAttributedString(string: item.primaryAction.title, attributes: [
            .font: NSFont.systemFont(ofSize: (isEditor ? 13 : 14) * max(0.75, s), weight: isEditor ? .semibold : .medium),
            .foregroundColor: palette.label.withAlphaComponent(palette.label.alphaComponent * lift)
        ])
        let alternates = item.alternateActions.count
        if isEditor, alternates > 0 {
            let count = alternates == 1 ? localized("1 Alternate Action") : localized("\(alternates) Alternate Actions")
            text.append(NSAttributedString(string: "  · " + count, attributes: [
                .font: NSFont.systemFont(ofSize: 12 * max(0.75, s), weight: .medium),
                .foregroundColor: palette.secondaryLabel.withAlphaComponent(palette.secondaryLabel.alphaComponent * lift)
            ]))
        }
        let size = text.size()
        let chip = NSSize(width: ceil(size.width) + 28 * max(0.75, s), height: ceil(size.height) + 14 * max(0.75, s))
        let rect = hintRect(size: chip, at: index, using: menuLayout, in: canvas)
        let shape = NSBezierPath(roundedRect: rect, xRadius: HostStyle.Radius.chip, yRadius: HostStyle.Radius.chip)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: (palette.isDark ? 0.45 : 0.18) * lift)
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        shadow.set()
        let fill = palette.isDark ? NSColor(srgbRed: 48 / 255, green: 52 / 255, blue: 70 / 255, alpha: 0.94)
            : NSColor(white: 1, alpha: 0.94)
        fill.withAlphaComponent(fill.alphaComponent * lift).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        text.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }

    /// Where a Slot's hint chip goes: beyond the key along its direction, or,
    /// where the canvas has no room there, slid around the Menu towards the
    /// top or bottom until it fits, so it never covers a Slot or its Edit
    /// control.
    func hintRect(size chip: NSSize, at index: Int, using menuLayout: RadialMenuLayout, in canvas: NSRect) -> NSRect {
        let s = Self.unit(menuLayout)
        let centre = CGPoint(x: canvas.midX, y: canvas.midY)
        let radius = menuLayout.outerRadius + raise(for: menuLayout) + 30 * s
        let keepOut = menuLayout.outerRadius + raise(for: menuLayout) + 6 * s
        let area = bounds.insetBy(dx: 2, dy: 2)
        func rect(at angle: CGFloat) -> NSRect {
            let anchor = CGPoint(x: centre.x + sin(angle) * radius, y: centre.y + cos(angle) * radius)
            let horizontal = sin(angle)
            let x = horizontal > 0.2 ? anchor.x : horizontal < -0.2 ? anchor.x - chip.width : anchor.x - chip.width / 2
            return NSRect(x: x, y: anchor.y - chip.height / 2, width: chip.width, height: chip.height)
        }
        func fits(_ rect: NSRect) -> Bool {
            let dx = max(rect.minX - centre.x, 0, centre.x - rect.maxX)
            let dy = max(rect.minY - centre.y, 0, centre.y - rect.maxY)
            return area.contains(rect) && (dx * dx + dy * dy).squareRoot() >= keepOut
        }
        var angle = slotArc(at: index).centre * 2 * .pi
        angle = atan2(sin(angle), cos(angle))
        let pole: CGFloat = cos(angle) >= 0 ? 0 : (angle >= 0 ? .pi : -.pi)
        let step = (pole >= angle ? 1 : -1) * CGFloat.pi / 90
        var candidate = angle
        while true {
            let placed = rect(at: candidate)
            if fits(placed) { return placed }
            if abs(pole - candidate) < abs(step) { break }
            candidate += step
        }
        let pinned = rect(at: pole)
        return NSRect(x: min(max(pinned.minX, area.minX), area.maxX - chip.width),
                      y: min(max(pinned.minY, area.minY), area.maxY - chip.height),
                      width: chip.width, height: chip.height)
    }

    // MARK: Runtime hint delay

    /// How long the pointer rests on a Slot before the Runtime Menu names
    /// its Primary Action.
    static let runtimeHintDelay: TimeInterval = 0.8
    private var hintDelayTimer: Timer?
    private var hintFadeTimer: Timer?
    /// The Slot whose hint is showing or fading in at runtime.
    private var hintIndex: Int?
    private var hintOpacity: CGFloat = 0

    private func scheduleRuntimeHint() {
        guard presentationMode == .runtime else { return }
        hintDelayTimer?.invalidate()
        hintDelayTimer = nil
        if hintIndex != nil, hintIndex != selectedIndex {
            hintFadeTimer?.invalidate()
            hintFadeTimer = nil
            hintIndex = nil
            hintOpacity = 0
            needsDisplay = true
        }
        guard let index = selectedIndex, slots.indices.contains(index), slots[index].item != nil,
              hintIndex != index else { return }
        // Drawn off screen, as tests and snapshots draw it, the hint shows
        // at once.
        guard window?.isVisible == true else {
            hintIndex = index
            hintOpacity = 1
            return
        }
        let timer = Timer(timeInterval: Self.runtimeHintDelay, repeats: false) { [weak self] _ in
            self?.revealRuntimeHint(at: index)
        }
        hintDelayTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    private func revealRuntimeHint(at index: Int) {
        hintDelayTimer = nil
        guard selectedIndex == index else { return }
        hintIndex = index
        hintOpacity = 0
        let start = ProcessInfo.processInfo.systemUptime
        let duration = HostStyle.reduceMotion ? 0.001 : 0.18
        hintFadeTimer?.invalidate()
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self, self.hintIndex == index else { timer.invalidate(); return }
            let t = min(1, CGFloat((ProcessInfo.processInfo.systemUptime - start) / duration))
            self.hintOpacity = 1 - (1 - t) * (1 - t)
            self.needsDisplay = true
            if t >= 1 { timer.invalidate(); self.hintFadeTimer = nil }
        }
        hintFadeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    /// The Primary Action the raised Slot's hint names; nil while none shows.
    var actionHint: String? {
        guard presentationMode == .runtime, alternateRingItemIndex == nil, let index = selectedIndex,
              slots.indices.contains(index) else { return nil }
        return slots[index].item?.primaryAction.title
    }

    private func drawFitted(_ image: NSImage, in rect: NSRect, fraction: CGFloat = 1) {
        let size = image.size
        let fit = min(rect.width / max(size.width, 1), rect.height / max(size.height, 1), 1)
        image.draw(in: NSRect(x: rect.midX - size.width * fit / 2, y: rect.midY - size.height * fit / 2,
                              width: size.width * fit, height: size.height * fit),
                   from: .zero, operation: .sourceOver, fraction: fraction)
    }

    private func slotPath(at index: Int, using menuLayout: RadialMenuLayout, in canvas: NSRect) -> NSBezierPath {
        if cachedPathLayout != menuLayout || cachedPathCanvas != canvas {
            cachedSlotPaths.removeAll(keepingCapacity: true)
            cachedPathLayout = menuLayout
            cachedPathCanvas = canvas
        }
        if let path = cachedSlotPaths[index] { return path }
        let path = wedgePath(slotArc(at: index), from: menuLayout.innerRadius, to: menuLayout.outerRadius, in: canvas)
        cachedSlotPaths[index] = path
        return path
    }

    /// The wedge over a Slot's arc, which moves while Slots move.
    private func wedgePath(_ arc: SlotArc, from innerRadius: CGFloat, to outerRadius: CGFloat,
                           in canvas: NSRect) -> NSBezierPath {
        let center = CGPoint(x: canvas.midX, y: canvas.midY)
        let path = NSBezierPath()
        path.appendArc(
            withCenter: center,
            radius: outerRadius,
            startAngle: 90 - (arc.centre + arc.width / 2) * 360,
            endAngle: 90 - (arc.centre - arc.width / 2) * 360
        )
        path.appendArc(
            withCenter: center,
            radius: innerRadius,
            startAngle: 90 - (arc.centre - arc.width / 2) * 360,
            endAngle: 90 - (arc.centre + arc.width / 2) * 360,
            clockwise: true
        )
        path.close()
        return path
    }

    private func drawSlotLabel(at index: Int, using menuLayout: RadialMenuLayout, in canvas: NSRect) {
        let slot = slots[index]
        let metrics = titleDrawingMetrics(at: index, using: menuLayout, in: canvas)
        let palette = self.palette
        let isUnavailable = slot.item?.primaryAction.isAvailable == false
        // Inherited Slots draw normally (#145): only their tag says they
        // follow the default Menu, so working Menu Items never look broken.
        // A Slot opening or closing shows its label as it gets room.
        let room = min(1, slotArc(at: index).width * CGFloat(max(slots.count, 1)))
        guard room > 0.3 else { return }
        let opacity: CGFloat = (isUnavailable ? 0.4 : 1) * pow((room - 0.3) / 0.7, 2)
        if appearanceConfiguration.showsMenuItemNames, slot.item != nil {
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = .center
            paragraphStyle.lineBreakMode = .byTruncatingTail
            let colour = slot.isEmpty ? palette.secondaryLabel : palette.label
            var attributes: [NSAttributedString.Key: Any] = [
                .font: metrics.layout.font,
                .paragraphStyle: paragraphStyle,
                .foregroundColor: colour.withAlphaComponent(colour.alphaComponent * opacity)
            ]
            attributes[.shadow] = HostStyle.glassTextShadow(dark: palette.isDark)
            (metrics.layout.text as NSString).draw(with: metrics.rect, options: [.usesLineFragmentOrigin,
                                                                               .truncatesLastVisibleLine],
                                                   attributes: attributes)
        }
        if let icon = menuIcon(at: index, metrics: metrics), let image = menuIconImage(for: icon) {
            drawFitted(image, in: icon.rect, fraction: opacity / (isUnavailable ? 0.4 : 1))
        }
        // A dragged Preset shown here: what it would be, under its name.
        if index == presetIncomingIndex, let caption = incomingCaption {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: max(9, 10.5 * Self.unit(menuLayout)), weight: .semibold),
                .foregroundColor: editorAccentColor.withAlphaComponent(opacity),
                .kern: 0.2
            ]
            let size = (caption as NSString).size(withAttributes: attributes)
            (caption as NSString).draw(at: CGPoint(x: metrics.rect.midX - size.width / 2,
                                                   y: metrics.rect.minY - 2 - size.height),
                                       withAttributes: attributes)
            return
        }
        if presentationMode == .editor, editorCentre.appName != nil, slot.appOverride == .overridden, !slot.isEmpty,
           let iconRect = metrics.iconRect {
            drawAppBadge(on: iconRect, using: menuLayout)
        }
        if let tag = appOverrideTag(for: slot) {
            drawTag(tag, under: slot.isEmpty ? CGRect(origin: metrics.point, size: .zero).insetBy(dx: 0, dy: -6)
                    : metrics.rect, using: menuLayout, palette: palette)
        }

        if presentationMode == .editor, allowsEditing, selectedIndex == index, slot.isEmpty {
            let hint = localized("DROP HERE") as NSString
            let hintAttributes: [NSAttributedString.Key: Any] = [
                .font: appearanceConfiguration.titleFont(ofSize: max(9, 10 * Self.unit(menuLayout)), weight: .bold),
                .foregroundColor: editorAccentColor
            ]
            let hintSize = hint.size(withAttributes: hintAttributes)
            hint.draw(at: CGPoint(x: metrics.point.x - hintSize.width / 2, y: metrics.point.y - hintSize.height / 2),
                      withAttributes: hintAttributes)
        }
    }

    /// The edited App's name on the cap, while its icon is not known.
    private func drawHubLabel(using menuLayout: RadialMenuLayout, in canvas: NSRect) {
        guard let label = hubLabelLayout(using: menuLayout, in: canvas) else { return }
        guard label.truncates else {
            label.text.draw(at: label.rect.origin, withAttributes: label.attributes)
            return
        }
        let truncating = NSMutableParagraphStyle()
        truncating.alignment = .center
        truncating.lineBreakMode = .byTruncatingTail
        var attributes = label.attributes
        attributes[.paragraphStyle] = truncating
        label.text.draw(
            with: label.rect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: attributes
        )
    }

    /// The centre's label as drawn: its text, attributes and rect, and
    /// whether it is wider than the centre allows and so truncated; nil
    /// while the centre shows an icon.
    private func hubLabelLayout(
        using menuLayout: RadialMenuLayout, in canvas: NSRect
    ) -> (text: NSString, attributes: [NSAttributedString.Key: Any], rect: NSRect, truncates: Bool)? {
        guard let hubLabel else { return nil }
        let center = CGPoint(x: canvas.midX, y: canvas.midY)
        let text = hubLabel as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: appearanceConfiguration.titleFont(ofSize: max(9, 11 * Self.unit(menuLayout)), weight: .semibold),
            .foregroundColor: palette.label
        ]
        let size = text.size(withAttributes: attributes)
        // An edited App's name may be longer than the centre is wide: it is
        // bounded by the centre's circle, inset to clear its edge.
        let available = max(Self.hubCircle(using: menuLayout, in: canvas).width - 2 * Self.hubLabelInset, 0)
        let width = min(size.width, available)
        let rect = NSRect(x: center.x - width / 2, y: center.y - size.height / 2, width: width, height: size.height)
        return (text, attributes, rect, width < size.width)
    }

    /// The space, in points, the centre's label keeps from each side of
    /// the centre's circle.
    private static let hubLabelInset: CGFloat = 4

    /// Whether the centre's label is truncated to fit; nil while it shows
    /// an icon.
    var hubLabelTruncates: Bool? {
        hubLabelLayout(using: layout, in: bounds)?.truncates
    }

    /// Shows `app`, the Current App of this invocation, in the centre of a
    /// Runtime Mode Menu: its icon's cap once `icon` is known, Spinnet's
    /// until then, and its name to VoiceOver throughout. Nil keeps Spinnet.
    /// Editor Mode ignores it and shows `showEditorCentre(_:)`'s centre.
    func showCurrentApp(_ app: CurrentApp?, icon: NSImage?) {
        guard presentationMode == .runtime else { return }
        currentApp = app
        currentAppIcon = app == nil ? nil : icon
        setAccessibilityLabel(app.map { localized("Spinnet Menu for \($0.name)") } ?? localized("Spinnet Menu"))
        hubAccessibilityElement.setAccessibilityLabel(app?.name ?? "Spinnet")
        hubAccessibilityElement.setAccessibilityRole(currentAppIcon == nil ? .staticText : .image)
        needsDisplay = true
    }

    /// Shows `centre`, the Menu Editor model's centre, in the centre of the
    /// Menu Editor: the edited App's cap or name, or Spinnet's cap for the
    /// default Menu. Runtime Mode ignores it.
    func showEditorCentre(_ centre: MenuEditorCentre) {
        guard presentationMode == .editor, centre != editorCentre else { return }
        editorCentre = centre
        setAccessibilityLabel(centre.appName.map { localized("Editor Mode Menu for \($0)") } ?? localized("Editor Mode Menu"))
        needsDisplay = true
    }

    /// Whether the Hub shows Spinnet's own cap: on the default Menu in the
    /// Editor, and in Runtime Mode until the Current App's icon is known.
    var hubShowsSpinnet: Bool {
        switch presentationMode {
        case .editor: return editorCentre.appName == nil
        case .runtime: return currentApp == nil || currentAppIcon == nil
        }
    }

    /// The Hub's radius at the present Menu Size.
    var hubRadius: CGFloat { Self.hubRadius(layout) }

    /// The text drawn in the centre: an edited App's name until its icon is
    /// read; nil while a cap shows.
    var hubLabel: String? {
        guard presentationMode == .editor, let name = editorCentre.appName, editorCentre.icon == nil else { return nil }
        return name
    }

    /// Where the centre's App icon is drawn, nil while none is: the Current
    /// App's in Runtime Mode, the edited App's in Editor Mode, in a square
    /// within the centre's visible circle, so it fits every Menu Size.
    var hubIconRect: NSRect? {
        hubIconRect(using: layout, in: bounds)
    }

    /// The side, in points, of the square a Current App's icon is drawn in
    /// at the present Menu Size; nil in Editor Mode, whose edited App's icon
    /// is read at `MenuEditorModel.editedAppIconPixelSide`, from
    /// `largestEditorHubIconSide(canvasDiameter:)`.
    var hubIconSide: CGFloat? {
        presentationMode == .runtime ? Self.hubIconSquare(using: layout, in: bounds).width : nil
    }

    private func hubIconRect(using menuLayout: RadialMenuLayout, in canvas: NSRect) -> NSRect? {
        guard hubIcon != nil else { return nil }
        return Self.hubIconSquare(using: menuLayout, in: canvas)
    }

    /// The App icon drawn in the centre: the Current App's in Runtime Mode,
    /// the edited App's in Editor Mode.
    private var hubIcon: NSImage? {
        switch presentationMode {
        case .editor: return editorCentre.icon
        case .runtime: return currentApp == nil ? nil : currentAppIcon
        }
    }

    /// The centre's visible circle: the Hub.
    private static func hubCircle(using menuLayout: RadialMenuLayout, in canvas: NSRect) -> NSRect {
        let radius = hubRadius(menuLayout)
        return NSRect(x: canvas.midX - radius, y: canvas.midY - radius, width: radius * 2, height: radius * 2)
    }

    /// The largest side, in points, of the square an Editor Mode Menu on a
    /// canvas `canvasDiameter` points wide draws an App's icon in: at the
    /// largest Menu Size, whose Menu fills the canvas.
    static func largestEditorHubIconSide(canvasDiameter: CGFloat) -> CGFloat {
        let outerRadius = max((canvasDiameter - 2 * RadialMenuLayout.defaultOverlayPadding) / 2, 1)
        let scale = outerRadius / 142
        let layout = RadialMenuLayout(itemCount: 1, innerRadius: 38 * scale, outerRadius: outerRadius,
                                      itemCenterRadius: MenuAppearanceConfiguration.itemCenterRadiusRatio * 142 * scale)
        return hubIconSquare(using: layout, in: .zero).width
    }

    private static func hubIconSquare(using menuLayout: RadialMenuLayout, in canvas: NSRect) -> NSRect {
        // The subject comes in its icon's full square: 1.4 times the radius.
        let side = (hubCircle(using: menuLayout, in: canvas).width / 2 * 1.4).rounded(.down)
        return NSRect(x: canvas.midX - side / 2, y: canvas.midY - side / 2, width: side, height: side)
    }

    /// The Menu's centre to VoiceOver: an element of its own, named after
    /// the Current App, or "Spinnet" without one. Runtime Mode only.
    private lazy var hubAccessibilityElement: NSAccessibilityElement = {
        let element = NSAccessibilityElement()
        element.setAccessibilityParent(self)
        element.setAccessibilityRole(.staticText)
        element.setAccessibilityLabel("Spinnet")
        return element
    }()

    override func accessibilityChildren() -> [Any]? {
        let children = super.accessibilityChildren() ?? []
        guard presentationMode == .runtime else { return children }
        hubAccessibilityElement.setAccessibilityFrameInParentSpace(Self.hubCircle(using: layout, in: bounds))
        return children + [hubAccessibilityElement]
    }

    /// Returns the actual title frame used by the virtual Menu renderer. It
    /// is kept as a single geometry seam so edit controls can make room for
    /// wrapped titles instead of assuming every title is one line tall.
    func menuTitleRect(at index: Int) -> NSRect {
        guard slots.indices.contains(index) else { return .zero }
        return titleDrawingMetrics(at: index, using: layout, in: bounds).rect
    }

    /// The Menu Item Icon drawn above the title at `index`, nil for an empty
    /// Slot. A symbol the running macOS lacks is drawn as the neutral one.
    func menuIcon(at index: Int) -> MenuIconDrawing? {
        guard slots.indices.contains(index) else { return nil }
        return menuIcon(at: index, metrics: titleDrawingMetrics(at: index, using: layout, in: bounds))
    }

    private func menuIcon(at index: Int, metrics: MenuTitleDrawingMetrics) -> MenuIconDrawing? {
        let slot = slots[index]
        guard let item = slot.item, let rect = metrics.iconRect else { return nil }
        // An unavailable Menu Item keeps its icon, dimmed to 40%.
        var drawing = iconDrawing(item.icon, in: rect, colour: glyphColour(dimmed: !item.primaryAction.isAvailable),
                                  isDimmed: slot.isInherited || !item.primaryAction.isAvailable)
        // A full-colour logo rests a little faded and paler and comes up to
        // full as its key rises, in steps of 0.05 so the images it is drawn
        // from stay few.
        if drawing.pictureURL != nil, !drawing.isTemplate {
            let lift = (min(max(raiseValue(at: index), 0), 1) * 20).rounded() / 20
            drawing.opacity *= 0.75 + 0.25 * lift
            drawing.saturation = 0.85 + 0.15 * lift
        }
        return drawing
    }

    /// The colour of the Menu's single-colour glyphs: the accent at the
    /// tone Material gives a primary colour in this theme (L* 40 on a Light
    /// Menu, 80 on a Dark one), its hue turned a little towards the Hub's
    /// main colour.
    private func glyphColour(dimmed: Bool) -> NSColor {
        var accent = editorAccentColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            accent = editorAccentColor.usingColorSpace(.sRGB) ?? editorAccentColor
        }
        let colour = MenuColourTone.glyphColour(accent: accent, tone: MenuColourTone.glyphTone(dark: palette.isDark),
                                                towardsHue: hubGlassLook.sourceHue)
        return dimmed ? colour.withAlphaComponent(0.4) : colour
    }

    /// `icon` as the Menu draws it in `rect`, its colour resolved for the
    /// Menu's Light or Dark theme. `isDimmed` gives a full-colour picture
    /// the fade a dimmed symbol's colour gives a symbol.
    private func iconDrawing(_ icon: MenuItemIcon, in rect: NSRect, colour: NSColor, isDimmed: Bool) -> MenuIconDrawing {
        var resolved = colour
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolved = colour.usingColorSpace(.sRGB) ?? colour
        }
        // A package picture is read from the installed package as it is
        // drawn: the dark picture in a Dark Menu when there is one. A picture
        // gone from disk draws the neutral symbol it carries.
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let pictureURL = icon.picture.flatMap { picture in
            (isDark ? picture.darkURL : nil) ?? picture.url
        }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        let isTemplate = pictureURL != nil && icon.picture?.isTemplate == true
        return MenuIconDrawing(
            symbolName: icon.drawable.symbolName, rect: rect, color: resolved,
            pictureURL: pictureURL, picture: pictureURL == nil ? nil : icon.picture, isDark: isDark, isTemplate: isTemplate,
            // A full-colour picture cannot take the dimmed colour; it fades.
            opacity: pictureURL != nil && !isTemplate && isDimmed ? 0.4 : 1
        )
    }

    /// The Command Icon drawn for the Alternate Action at `actionIndex` in
    /// the open Alternate Ring, above its title; nil while no ring is open.
    func alternateRingIcon(at actionIndex: Int) -> MenuIconDrawing? {
        guard let itemIndex = alternateRingItemIndex,
              let actions = slots[itemIndex].item?.alternateActions, actions.indices.contains(actionIndex),
              let ring = layout.alternateRing(itemIndex: itemIndex, actionCount: actions.count) else { return nil }
        let action = actions[actionIndex]
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let range = ring.angleRange(for: actionIndex)
        let mid = (range.lowerBound + range.upperBound) / 2
        let hovered = actionIndex == selectedAlternateIndex && action.isAvailable
        let radius = (Self.alternateRingVisibleInnerRadius(layout) + ring.outerRadius) / 2
            + (hovered ? 7 * Self.unit(layout) : 0)
        let location = CGPoint(x: center.x + sin(mid) * radius, y: center.y + cos(mid) * radius)
        let side = Self.alternateRingIconSide(for: layout)
        let rect = NSRect(x: location.x - side / 2, y: location.y + Self.alternateRingIconGap / 2,
                          width: side, height: side)
        return iconDrawing(action.icon, in: rect, colour: glyphColour(dimmed: !action.isAvailable),
                           isDimmed: !action.isAvailable)
    }

    private static let alternateRingIconGap: CGFloat = 4

    /// The side of an Alternate Action's icon: a little smaller than a
    /// Menu Item's, scaled with the Menu Size.
    private static func alternateRingIconSide(for menuLayout: RadialMenuLayout) -> CGFloat {
        max(12, (32 * unit(menuLayout)).rounded())
    }

    /// The image drawn for the Menu Item Icon at `index`, sized to its rect.
    func menuIconImage(at index: Int) -> NSImage? {
        menuIcon(at: index).flatMap(menuIconImage(for:))
    }

    private func menuIconImage(for icon: MenuIconDrawing) -> NSImage? {
        let key = MenuIconImageKey(symbolName: icon.symbolName, side: Int(icon.rect.width.rounded()), color: icon.color,
                                   picture: icon.picture, isDark: icon.isDark, isTemplate: icon.isTemplate, opacity: icon.opacity,
                                   saturation: icon.saturation)
        if let cached = menuIconImageCache[key] { return cached }
        if let picture = icon.picture, let source = PackagePictures.image(of: picture, isDark: icon.isDark), source.size.width > 0, source.size.height > 0 {
            let live = icon.rect.width * (icon.isTemplate ? MenuIconProportion.templatePicture : MenuIconProportion.colourPicture)
            let image = Self.pictureImage(source, side: live, tint: icon.isTemplate ? icon.color : nil,
                                          opacity: icon.opacity, saturation: icon.saturation)
            menuIconImageCache[key] = image
            return image
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: icon.rect.width * MenuIconProportion.symbol, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [icon.color]))
        // No accessibility description: VoiceOver reads the Menu Item's title.
        let image = NSImage(systemSymbolName: icon.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        menuIconImageCache[key] = image
        return image
    }

    /// A package picture aspect-fitted into a square of `side` points. The
    /// image draws its source each time it is drawn, at the destination's
    /// resolution, so a PDF stays vectors and a PNG is resampled from its own
    /// pixels at every Menu Size and display scale. A `tint` fills the
    /// picture's shape, as a template; otherwise `saturation` below 1 moves
    /// its colours that far towards grey.
    static func pictureImage(_ source: NSImage, side: CGFloat, tint: NSColor?, opacity: CGFloat,
                             saturation: CGFloat = 1) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
            let fit = min(bounds.width / source.size.width, bounds.height / source.size.height)
            let size = NSSize(width: source.size.width * fit, height: source.size.height * fit)
            let drawn = NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                               width: size.width, height: size.height)
            NSGraphicsContext.current?.imageInterpolation = .high
            if let tint {
                // Mask the tint by the picture's alpha in a layer of its own.
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                context.saveGState()
                context.setAlpha(opacity)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                source.draw(in: drawn, from: .zero, operation: .sourceOver, fraction: 1)
                tint.setFill()
                drawn.fill(using: .sourceIn)
                context.endTransparencyLayer()
                context.restoreGState()
            } else if saturation < 1, let context = NSGraphicsContext.current?.cgContext {
                // Grey laid on in saturation mode takes the colour down,
                // then the picture's own alpha cuts the layer back to it.
                context.saveGState()
                context.setAlpha(opacity)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                source.draw(in: drawn, from: .zero, operation: .sourceOver, fraction: 1)
                NSColor(white: 0.5, alpha: 1 - saturation).setFill()
                drawn.fill(using: .saturation)
                source.draw(in: drawn, from: .zero, operation: .destinationIn, fraction: 1)
                context.endTransparencyLayer()
                context.restoreGState()
            } else {
                source.draw(in: drawn, from: .zero, operation: .sourceOver, fraction: opacity)
            }
            return true
        }
    }

    /// The side, in points, of a Menu Item Icon: smaller as Slots crowd the
    /// ring, and scaled with the Menu Size.
    static func menuIconSide(for menuLayout: RadialMenuLayout) -> CGFloat {
        // The icon box is 38 points at Medium, whatever the Slot count: it
        // never shrinks with the title.
        (38 * unit(menuLayout)).rounded()
    }

    private func titleDrawingMetrics(
        at index: Int,
        using menuLayout: RadialMenuLayout,
        in canvas: NSRect
    ) -> MenuTitleDrawingMetrics {
        let s = Self.unit(menuLayout)
        let center = CGPoint(x: canvas.midX, y: canvas.midY)
        let angle = CGFloat.pi / 2 - slotArc(at: index).centre * 2 * .pi
        // A raised key carries its icon and title 9 points outward.
        let lift = slotDragPlaceholderIndex == index ? 0 : raiseValue(at: index)
        let radius = menuLayout.itemCenterRadius + 9 * s * lift
        let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
        let titleWidth = Self.menuTitleWidth(for: menuLayout)
        let font = menuTitleFont(size: Self.menuTitleFontSize(for: menuLayout) * appearanceConfiguration.fontScale)
        let lineHeight = ceil(font.ascender - font.descender + font.leading)
        let layout = MenuTitleLayout(text: slots[index].title, font: font,
                                     size: CGSize(width: titleWidth, height: lineHeight))
        let showsTitle = appearanceConfiguration.showsMenuItemNames
        let titleHeight = showsTitle ? lineHeight : 0
        // An occupied Slot draws its icon above its title, the two one block.
        let iconSide = slots[index].item == nil ? 0 : Self.menuIconSide(for: menuLayout)
        let iconGap = iconSide > 0 && showsTitle ? 5 * s : 0
        let blockHeight = titleHeight + iconSide + iconGap
        let baseTitleRect = NSRect(x: point.x - titleWidth / 2, y: point.y - blockHeight / 2,
                                   width: titleWidth, height: blockHeight)
        var titleRect = baseTitleRect
        var editButtonRect = NSRect.zero
        // The selected Slot carries Edit under its title, as on the Menu
        // Editor board: a 44 × 20 capsule 6 points below, the icon and
        // title where every Slot has them.
        if presentationMode == .editor, allowsEditing, slots[index].item != nil, index == selectedIndex {
            // Under the Default tag when the Slot has one, so both show.
            let tagRoom = appOverrideTag(for: slots[index]) == nil ? 0 : Self.tagHeight(menuLayout)
            editButtonRect = NSRect(x: (point.x - 22).rounded(), y: (baseTitleRect.minY - tagRoom - 6 - 20).rounded(),
                                    width: 44, height: 20)
        }
        // Split the block: the title at its foot, the icon centred above,
        // growing by 8% as the key rises.
        let grownSide = iconSide * (1 + 0.08 * lift)
        let iconRect = iconSide > 0
            ? NSRect(x: titleRect.midX - grownSide / 2, y: titleRect.maxY - iconSide / 2 - grownSide / 2,
                     width: grownSide, height: grownSide)
            : nil
        titleRect.size.height = max(titleHeight, 1)
        return MenuTitleDrawingMetrics(point: point, layout: layout, rect: titleRect,
                                       editButtonRect: editButtonRect, iconRect: iconRect)
    }

    private func menuTitleFont(size: CGFloat) -> NSFont {
        let key = MenuFontCacheKey(font: appearanceConfiguration.menuFont, weight: appearanceConfiguration.menuFontWeight,
                                   baseSize: Int((size * 10).rounded()))
        if let font = menuFontCache[key] { return font }
        let font = appearanceConfiguration.menuFont.makeFont(ofSize: size, weight: appearanceConfiguration.menuFontWeight)
        menuFontCache[key] = font
        return font
    }

    /// Menu Item names are 13 points at Medium and scale with Menu Size;
    /// Menu Font Size scales them again (`fontScale`).
    static func menuTitleFontSize(for menuLayout: RadialMenuLayout) -> CGFloat {
        max(9, 13 * unit(menuLayout))
    }

    /// A Slot's title may use 80% of the chord at its own radius, the
    /// title's centre about 22 points inside the pair's centre at Medium;
    /// beyond that it ends in an ellipsis. One Slot spans the ring, so its
    /// half-sector angle counts as 90° for the chord.
    static func menuTitleWidth(for menuLayout: RadialMenuLayout) -> CGFloat {
        let halfSectorAngle = min(.pi / CGFloat(menuLayout.itemCount), .pi / 2)
        let radius = max(menuLayout.itemCenterRadius - 22 * unit(menuLayout), 1)
        return max(36, 0.8 * 2 * radius * sin(halfSectorAngle))
    }

    private func titleLayout(
        for title: String,
        maxWidth: CGFloat,
        baseSize: CGFloat
    ) -> MenuTitleLayout {
        // Width changes by fractions of a point while the size Slider moves.
        // Reusing a conservative four-point bucket avoids remeasuring every
        // title on every sample without allowing text to exceed its sector.
        let widthBucket = max(1, Int(maxWidth / 4) * 4)
        let key = MenuTitleLayoutCacheKey(
            title: title,
            widthBucket: widthBucket,
            baseSize: Int(baseSize.rounded()),
            font: appearanceConfiguration.menuFont,
            weight: appearanceConfiguration.menuFontWeight
        )
        if let cached = menuTitleLayoutCache[key] {
            return cached
        }

        let fontKey = MenuFontCacheKey(
            font: appearanceConfiguration.menuFont,
            weight: appearanceConfiguration.menuFontWeight,
            baseSize: Int(baseSize.rounded())
        )
        let baseFont = menuFontCache[fontKey] ?? {
            let font = appearanceConfiguration.menuFont.makeFont(
                ofSize: baseSize,
                weight: appearanceConfiguration.menuFontWeight
            )
            menuFontCache[fontKey] = font
            return font
        }()
        let layout = MenuTitleLayoutEngine.layout(
            title: title,
            maxWidth: CGFloat(widthBucket),
            baseFont: baseFont
        )
        menuTitleLayoutCache[key] = layout
        return layout
    }
}

extension RadialMenuView: NSDraggingSource {
    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .move
    }

    /// Whether a point in the window's screen is far enough off the Menu
    /// that letting a Slot go there removes it.
    private func isOffMenu(_ screenPoint: NSPoint) -> Bool {
        guard let window else { return false }
        let point = convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        return hypot(point.x - bounds.midX, point.y - bounds.midY) > layout.outerRadius + 16
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        // The ghost flies back itself; the empty system image must not.
        session.animatesToStartingPositionsOnCancelOrFail = false
        slotDragMoved(toScreen: screenPoint)
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        slotDragEnded(atScreen: screenPoint, operation: operation)
    }

    /// The dragged Slot is at `screenPoint`.
    func slotDragMoved(toScreen screenPoint: NSPoint) {
        guard draggedSlotID != nil else { return }
        MenuDragGhost.current?.move(toScreen: screenPoint)
        // Off the Menu the ring closes over the Slot, as it will once it
        // is gone; a Menu keeps at least one Slot.
        let armed = isOffMenu(screenPoint) && (dragOriginalSlots?.count ?? 0) > 1
        if armed != dragRemovalArmed {
            dragRemovalArmed = armed
            if armed { previewSlotRemoval() } else { restoreAfterRemovalPreview() }
            onSlotDragPhase?(armed ? .removing : .moving)
        }
        updateSlotDragGhost()
    }

    /// The Slot drag ended at `screenPoint` having done `operation`.
    func slotDragEnded(atScreen screenPoint: NSPoint, operation: NSDragOperation) {
        defer {
            editorMouseDownIndex = nil
            editorMouseDownIsEdit = false
            editorDragStarted = false
            onSlotDragPhase?(nil)
        }
        guard operation.isEmpty, let id = draggedSlotID, let original = dragOriginalSlots,
              let index = original.firstIndex(where: { $0.id == id }) else { return }
        // Dragged off the Menu and let go: the Slot goes at once, the ring
        // already closed over it; the stage offers Undo.
        if dragRemovalArmed || isOffMenu(screenPoint), original.count > 1 {
            MenuDragGhost.current?.land(atScreen: nil)
            if !dragRemovalArmed { previewSlotRemoval() }
            if onEditorSlotRemove?(index) == true { return }
            cancelSlotMovePreview()
            return
        }
        // Let go elsewhere: everything goes back, the ghost to its Slot.
        cancelSlotMovePreview()
        MenuDragGhost.current?.cancel(toScreen: iconScreenPoint(at: index))
    }
}
