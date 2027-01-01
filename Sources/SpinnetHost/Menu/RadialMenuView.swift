import AppKit
import Carbon
import SpinnetCore
import SpinnetWindowing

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

    override class var cellClass: AnyClass? {
        get { HostFeedbackCell.self }
        set {}
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        answerPointer(.init(tint: .quiet, shape: .pill, motion: .capsule, inset: NSSize(width: 1, height: 1.5)))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func draw(_ dirtyRect: NSRect) {
        let shape = capsule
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
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.controlAccentColor
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }

    private var capsule: NSBezierPath {
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1.5), xRadius: (bounds.height - 3) / 2, yRadius: (bounds.height - 3) / 2)
    }

    override var focusRingMaskBounds: NSRect { capsule.bounds }
    override func drawFocusRingMask() { capsule.fill() }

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
        let width: CGFloat
        let font: NSFont
    }

    private struct MenuTitleDrawingMetrics {
        let point: CGPoint
        let layout: MenuTitleLayout
        let rect: NSRect
        let editButtonRect: NSRect
        let iconRect: NSRect?
    }

    struct MenuIconDrawing: Equatable {
        let symbolName: String
        let rect: NSRect
        let color: NSColor
        var pictureURL: URL? = nil
        var picture: MenuItemIcon.Picture? = nil
        var isDark = false
        var isTemplate = false
        var opacity: CGFloat = 1
        var lucide: LucideIcon? = nil
    }

    private struct MenuIconImageKey: Hashable {
        let symbolName: String
        let side: Int
        let color: NSColor
        let picture: MenuItemIcon.Picture?
        let isDark: Bool
        let isTemplate: Bool
        let opacity: CGFloat
        let lucide: LucideIcon?
    }
    private var menuIconImageCache: [MenuIconImageKey: NSImage] = [:]

    static let libraryPresetPasteboardType = NSPasteboard.PasteboardType(
        "com.spinnet.library-preset"
    )
    static let slotPasteboardType = NSPasteboard.PasteboardType(
        "com.spinnet.menu-slot"
    )

    private(set) var layout: RadialMenuLayout
    private(set) var slots: [MenuSlotPresentation]
    private var menuFontCache: [MenuFontCacheKey: NSFont] = [:]
    private var menuTitleLinesCache: [MenuTitleLayoutCacheKey: [String]] = [:]
    private var alternateRingLabelCache: [AlternateRingLabelKey: AlternateRingLabel] = [:]
    let presentationMode: RadialMenuPresentationMode
    private var currentApp: CurrentApp?
    private var currentAppIcon: NSImage?
    private var editorCentre = MenuEditorCentre.defaultMenu
    private let allowsEditing: Bool
    var takesPresetsOnly = false {
        didSet {
            guard takesPresetsOnly != oldValue, !allowsEditing else { return }
            if takesPresetsOnly { registerForDraggedTypes([Self.libraryPresetPasteboardType]) }
            else { unregisterDraggedTypes() }
        }
    }
    private var takesDrags: Bool { presentationMode == .editor && (allowsEditing || takesPresetsOnly) }
    private let previewScale: CGFloat
    private let previewCanvasDiameter: CGFloat?
    private let drawsAtMenuSize: Bool
    private var previewScreen: CGRect?
    private var previewRingSlot: Int?
    var previewRoom: CGFloat? {
        didSet {
            guard previewRoom != oldValue else { return }
            let fitted = previewLayout(for: appearanceConfiguration)
            guard fitted != layout else { return }
            layout = fitted
            layoutEditButtons()
            needsDisplay = true
        }
    }
    private var appearanceConfiguration = MenuAppearanceConfiguration()
    private var editorMouseDownIndex: Int?
    private var editorMouseDownIsEdit = false
    private var editorDragStarted = false
    private(set) var hoveredIndex: Int?
    private var editButtons: [Int: NSButton] = [:]
    private var editReveal: Timer?
    private(set) var selectedIndex: Int? {
        didSet {
            if oldValue != selectedIndex {
                if pressedIndex != selectedIndex { pressedIndex = nil }
                updateRaiseTargets()
                scheduleRuntimeHint()
                NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
            }
        }
    }

    private(set) var editorShowsSelection = true {
        didSet {
            guard oldValue != editorShowsSelection else { return }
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
    var onAlternateSelection: ((Int, CGPoint) -> Void)?
    var onAlternateActionSelection: ((Int, ActionID) -> Void)?
    var onPrepareAlternateRing: (() -> Bool)?
    var onCancel: (() -> Void)?
    var onEditorSelection: ((Int) -> Void)?
    var onEditorEditRequested: ((Int) -> Void)?
    var onEditorSlotDuplicateRequested: ((Int) -> Void)?
    var onEditorSlotDeleteRequested: ((Int) -> Void)?
    var onEditorSlotEmptyRequested: ((Int) -> Void)?
    var onEditorSlotResetRequested: ((Int) -> Void)?
    var onEditorSlotAllowRequested: ((Int) -> Void)?
    var onPresetDrop: ((String, Int) -> Bool)?
    var onPresetInsert: ((String, Int) -> Bool)?
    var onSlotDrop: (([UUID], UUID) -> Bool)?
    var onEditorSlotRemove: ((Int) -> Bool)?
    var onSlotDragPhase: ((SlotDragPhase?) -> Void)?
    var presetPreview: ((String) -> (title: String, icon: MenuItemIcon)?)?

    enum SlotDragPhase: Equatable { case moving, removing }

    enum PresetDropTarget: Equatable {
        case fill(Int)
        case replace(Int)
        case insert(Int)
        case full
    }
    private(set) var presetDropTarget: PresetDropTarget?
    private var incomingPreset: (id: String, title: String, icon: MenuItemIcon)?
    private var incomingOriginal: (index: Int, slot: MenuSlotPresentation)?
    private(set) var presetIncomingIndex: Int?
    private var awaitsInsertedSlot = false
    private static let insertionPlaceholderID = UUID()

    private(set) var editorSlots: [EditorMenuSlot] = []

    private(set) lazy var layers = MenuLayers(view: self)
    private var askedMoment: TimeInterval?
    private var askedRaise: CGFloat?

    /// Everything drawn must follow from `moment` alone, so a frame can be
    /// worked out before it is shown. `.infinity` is the Menu once settled.
    func at<Value>(_ moment: TimeInterval, raise: CGFloat? = nil, _ body: () -> Value) -> Value {
        let outer = (askedMoment, askedRaise)
        defer { (askedMoment, askedRaise) = outer }
        askedMoment = moment
        askedRaise = raise
        return body()
    }

    private var moment: TimeInterval { askedMoment ?? CACurrentMediaTime() }

    private var dragOriginalSlots: [EditorMenuSlot]?
    private var draggedSlotID: UUID?
    private var dragDirection: CircularSlotReorder.Direction?
    private var previousDragAngle: CGFloat?
    private var slotArcOrigins: [UUID: SlotArc] = [:]
    private var slotMotionStarted: TimeInterval?
    private var slotMotionDuration: TimeInterval = 0.18
    private var gapBeforeRemoval: Int?
    private(set) var dragRemovalArmed = false {
        didSet {
            guard dragRemovalArmed != oldValue else { return }
            HostSystemInput.setCursor(dragRemovalArmed ? .disappearingItem : .arrow)
            needsDisplay = true
        }
    }

    private var isDragUnderWay: Bool { dragOriginalSlots != nil || incomingBaseSlots != nil }

    var mayChangeCountAgain: Bool { isDragUnderWay || presentationMode == .editor && MenuDragGhost.current != nil }

    var slotDragPlaceholderIndex: Int? {
        guard let draggedSlotID else { return nil }
        return editorSlots.firstIndex { $0.id == draggedSlotID }
    }

    struct SlotArc: Equatable {
        var centre: CGFloat
        var width: CGFloat
    }

    func slotArc(at index: Int) -> SlotArc {
        let count = CGFloat(max(slots.count, 1))
        let target = SlotArc(centre: CGFloat(index) / count, width: 1 / count)
        guard let origin = slotArcOrigin(at: index) else { return target }
        let progress = slotMotionProgress
        guard progress < 1 else { return target }
        let eased = 1 - pow(1 - progress, 3)
        var turn = target.centre - origin.centre
        turn -= turn.rounded()
        return SlotArc(centre: origin.centre + turn * eased, width: origin.width + (target.width - origin.width) * eased)
    }

    private func slotArcOrigin(at index: Int) -> SlotArc? {
        guard !slotArcOrigins.isEmpty, slotDragPlaceholderIndex != index, editorSlots.indices.contains(index) else { return nil }
        return slotArcOrigins[editorSlots[index].id]
    }

    private var slotMotionProgress: CGFloat {
        guard moment != .infinity else { return 1 }
        guard let started = slotMotionStarted else { return 0 }
        return CGFloat(min(1, max(0, (moment - started) / slotMotionDuration)))
    }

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

    private func animateSlotArcs(from arcs: [UUID: SlotArc], duration: TimeInterval = 0.18) {
        stopSlotMotion()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !arcs.isEmpty else { return }
        var origins: [UUID: SlotArc] = [:]
        for index in editorSlots.indices {
            let id = editorSlots[index].id
            if let arc = arcs[id] { origins[id] = arc; continue }
            if let previous = editorSlots[..<index].last(where: { arcs[$0.id] != nil }), let arc = arcs[previous.id] {
                origins[id] = SlotArc(centre: arc.centre + arc.width / 2, width: 0)
            } else if let next = editorSlots[(index + 1)...].first(where: { arcs[$0.id] != nil }), let arc = arcs[next.id] {
                origins[id] = SlotArc(centre: arc.centre - arc.width / 2, width: 0)
            }
        }
        slotArcOrigins = origins
        slotMotionDuration = duration
        needsDisplay = true
        // A Menu that is not displayed moves all the same.
        DispatchQueue.main.async { [weak self] in self?.beginSlotMotion() }
    }

    func beginSlotMotion() {
        guard slotMotionStarted == nil, !slotArcOrigins.isEmpty else { return }
        slotMotionStarted = CACurrentMediaTime()
        scheduleSettling()
    }

    private func stopSlotMotion() {
        slotMotionStarted = nil
        slotArcOrigins.removeAll(keepingCapacity: true)
        needsDisplay = true
    }

    private var editedAppID: AppBundleIdentifier?

    func updateEditorSlots(
        _ slots: [EditorMenuSlot],
        appearance: MenuAppearanceConfiguration,
        editedAppID: AppBundleIdentifier? = nil
    ) {
        let sameMenu = self.editedAppID == editedAppID
        self.editedAppID = editedAppID
        if let original = dragOriginalSlots {
            if sameMenu, slots == original, appearance == appearanceConfiguration { return }
            if sameMenu, slots == editorSlots {
                finishSlotMovePreview()
            } else {
                cancelSlotMovePreview()
                if editorDragStarted { MenuDragGhost.current?.cancel() }
            }
        }
        if sameMenu, let base = incomingBaseSlots, !awaitsInsertedSlot, slots == base,
           appearance == appearanceConfiguration { return }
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

    private func showTransientSlots(_ order: [EditorMenuSlot], selecting selected: Int?) {
        let arcs = currentSlotArcs
        let countChanged = order.count != editorSlots.count
        carryRaises(to: order)
        editorSlots = order
        slots = order.map(\.presentation)
        if countChanged { layout = previewLayout(for: appearanceConfiguration) }
        selectedIndex = selected
        animateSlotArcs(from: arcs)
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
        let begins = dragOriginalSlots == nil || draggedSlotID != id
        if dragOriginalSlots == nil { dragOriginalSlots = editorSlots }
        draggedSlotID = id
        guard let original = dragOriginalSlots,
              let source = original.firstIndex(where: { $0.id == id }) else { return false }
        let noChange = editedAppID != nil && original[source].presentation.isEmpty && original[target].presentation.isEmpty
        let destination = noChange ? source : target
        let plan = CircularSlotReorder(count: original.count, source: source, target: destination,
                                       preferredDirection: dragDirection ?? .clockwise, swapping: editedAppID != nil)
        if source != destination { dragDirection = plan.direction }
        let reordered = plan.order.enumerated().map { index, from in
            let slot = original[from]
            guard editedAppID != nil, index != from else { return slot }
            var presentation = slot.presentation
            presentation.appOverride = original[index].presentation.appOverride == .added ? .added : .overridden
            return EditorMenuSlot(id: slot.id, presentation: presentation)
        }
        guard editorSlots != reordered else {
            if begins {
                layoutEditButtons()
                needsDisplay = true
            }
            return true
        }
        showTransientSlots(reordered, selecting: destination)
        return true
    }

    private func previewSlotRemoval() {
        guard let id = draggedSlotID, let original = dragOriginalSlots,
              editorSlots.contains(where: { $0.id == id }) else { return }
        gapBeforeRemoval = slotDragPlaceholderIndex
        showTransientSlots(original.filter { $0.id != id }, selecting: nil)
    }

    private func restoreAfterRemovalPreview() {
        guard let id = draggedSlotID, let original = dragOriginalSlots,
              !editorSlots.contains(where: { $0.id == id }),
              let source = original.firstIndex(where: { $0.id == id }) else { return }
        let target = min(gapBeforeRemoval ?? source, original.count - 1)
        gapBeforeRemoval = nil
        previewSlotMove(id: id, to: target)
    }

    func cancelSlotMovePreview() {
        dragRemovalArmed = false
        gapBeforeRemoval = nil
        guard let original = dragOriginalSlots else { return }
        let arcs = currentSlotArcs
        stopSlotMotion()
        let countChanged = original.count != editorSlots.count
        carryRaises(to: original)
        editorSlots = original
        slots = original.map(\.presentation)
        if countChanged { layout = previewLayout(for: appearanceConfiguration) }
        selectedIndex = original.firstIndex(where: { $0.id == draggedSlotID })
        dragOriginalSlots = nil
        draggedSlotID = nil
        dragDirection = nil
        previousDragAngle = nil
        if window != nil { animateSlotArcs(from: arcs) }
        rebuildEditButtons()
        updateRaiseTargets()
        needsDisplay = true
    }

    /// Keeps the order a drop chose: the Menu that comes back from the model
    /// is the one already on screen, so nothing jumps back first.
    private func finishSlotMovePreview() {
        dragRemovalArmed = false
        gapBeforeRemoval = nil
        guard let original = dragOriginalSlots else { return }
        if editedAppID != nil, original.count == editorSlots.count {
            // Keep animation with the swapped contents when restoring the Slot identities.
            let origins = slotArcOrigins
            slotArcOrigins = [:]
            editorSlots = zip(original, editorSlots).map { slot, shown in
                slotArcOrigins[slot.id] = origins[shown.id]
                return EditorMenuSlot(id: slot.id, presentation: shown.presentation)
            }
        }
        dragOriginalSlots = nil
        draggedSlotID = nil
        dragDirection = nil
        previousDragAngle = nil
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
            needsDisplay = true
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
            forgetIconImages()
            clearSelection()
            updateRaiseTargets()
        }
        if appearanceChanged {
            if renderingAppearanceChanged { forgetIconImages() }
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

    func redraw(slots: [MenuSlotPresentation]) {
        guard self.slots != slots else { return }
        self.slots = slots
        updateAccessibilityValue()
        needsDisplay = true
    }

    func reload(slots: [MenuSlotPresentation]) {
        self.slots = slots
        forgetIconImages()
        layout = previewLayout(for: appearanceConfiguration)
        updateFrameSize(for: layout)
        clearSelection()
        updateRaiseTargets()
        rebuildEditButtons()
        needsDisplay = true
    }

    func applyAppearance(_ appearance: MenuAppearanceConfiguration) {
        if appearanceAffectsRendering(from: appearanceConfiguration, to: appearance) {
            forgetIconImages()
        }
        appearanceConfiguration = appearance
        editorAccentColor = appearance.accentColor
        self.appearance = appearance.appearance
        layout = previewLayout(for: appearance)
        updateFrameSize(for: layout)
        layoutEditButtons()
        needsDisplay = true
    }

    func showMenuSize(of appearance: MenuAppearanceConfiguration) {
        update(slots: slots, appearance: appearance)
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

    private func forgetIconImages() {
        menuIconImageCache.removeAll(keepingCapacity: true)
    }

    var geometryLayout: RadialMenuLayout {
        layout
    }

    private func previewLayout(for appearance: MenuAppearanceConfiguration) -> RadialMenuLayout {
        if let previewScreen {
            return appearance.layout(slotCount: slots.count, alternateActionMode: alternateActionMode, in: previewScreen)
        }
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
        if drawsAtMenuSize { return scaleToPreviewRoom(baseLayout.outerRadius) }

        let minimumScale = MenuAppearanceConfiguration.menuSizeMinimumPercentage / 100
        let maximumScale = MenuAppearanceConfiguration.menuSizeMaximumPercentage / 100
        let normalizedScale = min(
            max((appearance.scale / MenuAppearanceConfiguration.mediumGeometryScale - minimumScale)
                / (maximumScale - minimumScale), 0),
            1
        )
        let previewFillRatio = 0.82 + 0.18 * sqrt(normalizedScale)
        let targetDiameter = previewCanvasDiameter * previewFillRatio
        let targetOuterRadius = max(
            (targetDiameter - 2 * RadialMenuLayout.defaultOverlayPadding) / 2,
            1
        )
        return min(previewScale, targetOuterRadius / baseLayout.outerRadius)
    }

    private func scaleToPreviewRoom(_ radius: CGFloat) -> CGFloat {
        let largest = MenuAppearanceConfiguration.largestOuterRadius, medium = MenuAppearanceConfiguration.mediumOuterRadius
        guard let room = previewRoom.map({ $0 / 2 }), room < largest else { return 1 }
        guard room > medium else { return min(1, room / radius) }
        guard radius > medium else { return 1 }
        return (medium + (radius - medium) * (room - medium) / (largest - medium)) / radius
    }

    private func previewFrameSize(for layout: RadialMenuLayout) -> NSSize {
        let diameter = previewCanvasDiameter ?? (presentationMode == .runtime
            ? (layout.outerRadius + layout.alternateRingPadding) * 2 : layout.contentDiameter)
        return NSSize(width: diameter, height: diameter)
    }

    func setRuntimeLayout(_ fittedLayout: RadialMenuLayout) {
        guard presentationMode == .runtime else { return }
        layout = fittedLayout
        forgetIconImages()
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

    static func libraryPresetID(from pasteboard: NSPasteboard) -> String? {
        guard pasteboard.data(forType: Self.slotPasteboardType) == nil else { return nil }
        return pasteboard.string(forType: Self.libraryPresetPasteboardType)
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
            pressedIndex = alternateRingItemIndex == nil ? selectedIndex : nil
            return
        }
        guard allowsEditing else {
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
        let point = convert(event.locationInWindow, from: nil)
        updateSelection(at: point)
        guard let selectedIndex else { return }
        if alternateActionMode == .alternateRing {
            openAlternateRing(for: selectedIndex)
        } else {
            onAlternateSelection?(selectedIndex, point)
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
                    let center = CGPoint(x: bounds.midX, y: bounds.midY)
                    onAlternateSelection?(index, layout.itemCenter(index: index, center: center))
                }
            } else {
                onPrimarySelection?(index)
            }
        default:
            super.keyDown(with: event)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takesDrags else { return [] }
        return dropOperation(for: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takesDrags else { return [] }
        return dropOperation(for: sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        guard takesDrags else { return }
        if let sender, bounds.contains(convert(sender.draggingLocation, from: nil)) { return }
        // The source decides whether releasing outside removes the Slot or
        // cancels the drag, even after the pointer leaves this view.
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
        if !awaitsInsertedSlot, incomingPreset != nil || presetDropTarget != nil { withdrawIncoming() }
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard takesDrags else { return false }
        if !isSlotDrag(sender), let presetID = Self.libraryPresetID(from: sender.draggingPasteboard) {
            return dropPreset(presetID, at: convert(sender.draggingLocation, from: nil))
        }
        guard let source = slotDragSource(sender), let index = updateDropTarget(sender),
              previewSlotMove(id: source, to: index) else { return false }
        let finalIDs = editorSlots.map(\.id)
        let accepted = onSlotDrop?(finalIDs, source) ?? false
        if accepted {
            MenuDragGhost.current?.land(atScreen: iconScreenPoint(at: index))
            finishSlotMovePreview()
        } else {
            cancelSlotMovePreview()
            MenuDragGhost.current?.cancel()
        }
        return accepted
    }

    private func slotDragSource(_ sender: NSDraggingInfo) -> UUID? {
        guard allowsEditing, isSlotDrag(sender),
              let id = sender.draggingPasteboard.string(forType: Self.slotPasteboardType).flatMap(UUID.init(uuidString:)),
              !editorDragStarted || draggedSlotID == id else { return nil }
        return id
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
        guard let id = slotDragSource(sender) else { return [] }
        if dragRemovalArmed { return .move }
        guard previewSlotMove(id: id, to: target) else { return [] }
        updateSlotDragGhost()
        return .move
    }

    func presetTarget(at point: CGPoint) -> PresetDropTarget? {
        let base = incomingBaseSlots ?? editorSlots
        let count = base.count, hasRoom = count < MenuConfiguration.maximumSlotCount
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let distance = hypot(point.x - centre.x, point.y - centre.y)
        if distance <= Self.hubRadius(layout) + 4 {
            if let empty = base.firstIndex(where: { $0.presentation.isEmpty }) { return .fill(empty) }
            return hasRoom ? .insert(count) : .full
        }
        guard distance <= layout.outerRadius + raise(for: layout) + 30 * Self.unit(layout) else { return nil }
        var turns = (CGFloat.pi / 2 - atan2(point.y - centre.y, point.x - centre.x)) / (2 * .pi)
        turns -= floor(turns)
        if case .insert = presetDropTarget, let index = presetIncomingIndex, editorSlots.indices.contains(index) {
            let arc = slotArc(at: index)
            var offset = turns - arc.centre
            offset -= offset.rounded()
            if abs(offset) <= arc.width / 2 { return presetDropTarget }
        }
        guard count > 0 else { return .insert(0) }
        let position = turns * CGFloat(count) + 0.5
        let index = Int(floor(position)) % count
        let fraction = position - floor(position)
        if hasRoom {
            if fraction < 0.2 { return .insert(index) }
            if fraction > 0.8 { return .insert(index + 1) }
        }
        if base[index].presentation.isEmpty { return .fill(index) }
        guard takesPresetsOnly else { return .replace(index) }
        return hasRoom ? .insert(index) : .full
    }

    private func presetLabel(for target: PresetDropTarget) -> (text: String, tone: MenuDragGhost.Tone) {
        switch target {
        case .insert(let index): return (localized("Insert as Slot \(index + 1)"), .action)
        case .fill(let index): return (localized("Fill Slot \(index + 1)"), .action)
        case .replace(let index): return (localized("Replace Slot \(index + 1)"), .action)
        case .full:
            let most = MenuConfiguration.maximumSlotCount
            return (localized("The Menu is full (\(most) / \(most))"), .blocked)
        }
    }

    private var incomingBaseSlots: [EditorMenuSlot]?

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
        updateRaiseTargets()
        needsDisplay = true
    }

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
        updateRaiseTargets()
        needsDisplay = true
    }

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
            ghost?.land(atScreen: landing)
            return accepted
        }
    }

    static func previewSlot(title: String, icon: MenuItemIcon,
                            availability: ActionAvailability = .available) -> MenuSlotPresentation? {
        let id = ActionID("spinnet.drag-preview") // Not localized: an identifier no Action has
        guard let configuration = try? MenuItemConfiguration(primaryActionID: id) else { return nil }
        return .occupied(MenuItemPresentation(
            configuration: configuration,
            primaryAction: MenuActionPresentation(actionID: id, title: title, availability: availability),
            alternateActions: [], defaultTitle: title, icon: icon))
    }

    private func iconScreenPoint(at index: Int) -> NSPoint? {
        guard slots.indices.contains(index), let window else { return nil }
        let metrics = titleDrawingMetrics(at: index)
        let rect = metrics.iconRect ?? metrics.rect
        return window.convertPoint(toScreen: convert(NSPoint(x: rect.midX, y: rect.midY), to: nil))
    }

    private func updateSlotDragGhost() {
        guard let draggedSlotID, let ghost = MenuDragGhost.current else { return }
        if dragRemovalArmed {
            ghost.show(label: localized("Remove Slot"), tone: .removal, compact: true, shrinks: true)
        } else if let index = slotDragPlaceholderIndex, let original = dragOriginalSlots {
            if original[index].id == draggedSlotID {
                ghost.show(label: nil)
            } else if editedAppID != nil, !original[index].presentation.isEmpty {
                ghost.show(label: localized("Swap with Slot \(index + 1)"))
            } else {
                ghost.show(label: localized("Move to Slot \(index + 1)"))
            }
        }
    }

    private func beginEditorDrag(with event: NSEvent) {
        guard !editorMouseDownIsEdit,
              !editorDragStarted,
              let sourceIndex = editorMouseDownIndex,
              slots.indices.contains(sourceIndex),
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
        let blank = NSImage(size: NSSize(width: 1, height: 1), flipped: false) { _ in true }
        draggingItem.setDraggingFrame(NSRect(x: point.x, y: point.y, width: 1, height: 1), contents: blank)
        if let window {
            let slot = slots[sourceIndex]
            MenuDragGhost.begin(in: window, icon: MenuDragGhost.iconImage(slot.item?.icon, appearance: effectiveAppearance),
                                title: slot.item?.title ?? localized("Empty Slot"), at: NSEvent.mouseLocation,
                                followsPointer: true)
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
        let isSlotDrag = isSlotDrag(sender)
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
            if distance < step * 0.62 { return current }
        }
        updateHover(at: point)
        return index
    }

    private func slotIndex(at point: CGPoint) -> Int? {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        guard hypot(point.x - center.x, point.y - center.y) > hubRadius else { return nil }
        return layout.hitTest(point: point, center: center)
    }

    private func makeEditorContextMenu(for index: Int) -> NSMenu {
        let slot = slots[index]
        let menu = HostRowMenu()
        menu.title = localized("Slot \(index + 1)")

        // A menu can deliver its action after the editor has switched Apps or renumbered Slots.
        let app = editedAppID, original = editorSlots
        func command(_ title: String, icon: LucideIcon, action: ((Int) -> Void)?) -> HostMenuItem {
            HostMenuItem(title, icon: icon) { [weak self] in
                guard let self, self.allowsEditing, self.editedAppID == app, self.editorSlots == original else { return }
                action?(index)
            }
        }

        if let missing = missingAccess(at: index) {
            let allow = command(missing.allowTitle, icon: .circleAlert, action: onEditorSlotAllowRequested)
            allow.toolTip = missing.localizedDescription
            menu.addItem(allow)
            menu.addItem(.separator())
        }

        if slot.item != nil {
            let edit = command(localized("Edit Slot"), icon: .pencil, action: onEditorEditRequested)
            edit.toolTip = localized("Choose the Slot's Actions or give the Slot a custom name")
            menu.addItem(edit)
            let duplicate = command(localized("Duplicate Slot"), icon: .copy, action: onEditorSlotDuplicateRequested)
            duplicate.isEnabled = slots.count < MenuConfiguration.maximumSlotCount
            duplicate.toolTip = duplicate.isEnabled
                ? localized("Copy this Menu Item to a new Slot beside it")
                : localized("The Menu is full (\(slots.count) / \(MenuConfiguration.maximumSlotCount))")
            menu.addItem(duplicate)
            menu.addItem(.separator())
        }

        if let appOverride = slot.appOverride {
            let empty = command(localized("Empty Slot for This App"), icon: .eraser, action: onEditorSlotEmptyRequested)
            empty.isEnabled = !slot.isEmpty
            empty.toolTip = localized("Show no Menu Item in this Slot while this App is the Current App")
            menu.addItem(empty)
            if appOverride != .added {
                let reset = command(localized("Reset to Default"), icon: .rotateCcw, action: onEditorSlotResetRequested)
                reset.isEnabled = appOverride == .overridden
                reset.toolTip = localized("Use the default Menu's Menu Item in this Slot for this App")
                menu.addItem(reset)
            }
            menu.addItem(.separator())
        }

        let delete = command(localized("Delete Slot"), icon: .trash2, action: onEditorSlotDeleteRequested)
        delete.isEnabled = slots.count > 1
        delete.toolTip = delete.isEnabled
            ? localized("Delete this Slot")
            : localized("A Menu must contain at least one Slot")
        menu.addItem(delete)
        return menu
    }

    private func rebuildEditButtons() {
        guard presentationMode == .editor, allowsEditing else { return }
        for index in Array(editButtons.keys) where !slots.indices.contains(index) {
            // A drag may bring the Slot back: a new button takes longer than
            // everything else that shows it again.
            if isDragUnderWay { editButtons[index]?.isHidden = true; continue }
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
    /// after them leaves every control off its Slot. Settings updates a new
    /// Menu before it is sized, which is exactly that order.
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
        editReveal?.invalidate()
        editReveal = nil
        for (index, button) in editButtons where slots.indices.contains(index) {
            let carriesEdit = slots[index].item != nil && !isDragUnderWay && index == selectedIndex
            let risen = raiseValue(at: index) >= 0.5
            button.isHidden = !carriesEdit || !risen
            button.frame = editorEditButtonRect(at: index)
            guard carriesEdit, window != nil else { continue }
            if let layer = button.layer { layers.carry(layer, withSlotAt: index) }
            let now = CACurrentMediaTime()
            if let halfway = motionMoments(from: now).first(where: { moment in at(moment) { (raiseValue(at: index) >= 0.5) != risen } }) {
                editReveal = after(halfway - now) { $0.layoutEditButtons() }
            }
        }
    }

    func editorEditButtonRect(at index: Int) -> NSRect {
        guard presentationMode == .editor,
              allowsEditing,
              slots.indices.contains(index),
              slots[index].item != nil else {
            return .zero
        }
        return at(.infinity) { titleDrawingMetrics(at: index).editButtonRect }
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
        selectedIndex = slotIndex(at: point)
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
        if slotIndex(at: point) != nil { return true }
        guard let itemIndex = alternateRingItemIndex,
              let actions = slots[itemIndex].item?.alternateActions,
              let ring = layout.alternateRing(itemIndex: itemIndex, actionCount: actions.count) else { return false }
        return ring.hitTest(point: point, center: center) != nil
    }

    var isDemonstration = false {
        didSet { if isDemonstration { demonstrate(nil) } }
    }

    func demonstrate(_ index: Int?, pressed: Bool = false) {
        guard isPreview, isDemonstration else { return }
        selectedIndex = index.flatMap { slots.indices.contains($0) ? $0 : nil }
        pressedIndex = pressed ? selectedIndex : nil
    }

    func previewAtActualSize(in screen: CGRect, mode: AlternateActionMode, ringSlot next: Int?) {
        guard isPreview else { return }
        if previewScreen != screen || alternateActionMode != mode {
            previewScreen = screen
            alternateActionMode = mode
            layout = previewLayout(for: appearanceConfiguration)
            needsDisplay = true
        }
        guard previewRingSlot != next || (next != nil && selectedIndex == nil) else { return }
        previewRingSlot = next
        closeAlternateRing()
        if let next {
            openAlternateRing(for: next)
        } else {
            selectedIndex = hoveredIndex
            updateAccessibilityValue()
        }
        needsDisplay = true
    }

    // The stage is flipped. Include every configured arc so hovering cannot shift a panned preview.
    var previewExtent: CGRect {
        let radius = layout.outerRadius
        var extent = CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
        if previewRingSlot != nil {
            for index in slots.indices {
                guard let ring = alternateRing(of: index) else { continue }
                let arc = CGMutablePath()
                let angle = ring.centerAngle - .pi / 2
                arc.addArc(center: .zero, radius: ring.outerRadius, startAngle: angle - ring.span / 2,
                           endAngle: angle + ring.span / 2, clockwise: false)
                extent = extent.union(arc.boundingBoxOfPath)
            }
        }
        let padding = RadialMenuLayout.defaultOverlayPadding
        return extent.insetBy(dx: -padding, dy: -padding)
    }

    private func updateHover(at point: CGPoint?) {
        guard !isDemonstration else { return }
        let nextIndex = point.flatMap(slotIndex(at:))
        if let fallback = previewRingSlot {
            if let point, let index = alternateRingItemIndex, let ring = alternateRing(of: index),
               let action = ring.hitTest(point: point, center: CGPoint(x: bounds.midX, y: bounds.midY)) {
                guard selectedAlternateIndex != action else { return }
                selectedAlternateIndex = action
                updateAccessibilityValue()
                needsDisplay = true
                return
            }
            let index = nextIndex ?? fallback
            hoveredIndex = nextIndex
            guard selectedIndex != index || selectedAlternateIndex != nil else { return }
            if alternateRing(of: index) != nil {
                openAlternateRing(for: index)
            } else {
                closeAlternateRing()
                selectedIndex = index
                updateAccessibilityValue()
            }
            return
        }
        guard hoveredIndex != nextIndex else { return }
        hoveredIndex = nextIndex
        needsDisplay = true
        if presentationMode == .editor {
            toolTip = nextIndex.flatMap(missingAccess(at:))?.localizedDescription
        }
        if isPreview {
            selectedIndex = nextIndex
            updateAccessibilityValue()
            return
        }
        guard presentationMode == .editor, allowsEditing, dragOriginalSlots == nil, NSEvent.pressedMouseButtons == 0 else { return }
        if let nextIndex {
            if nextIndex != selectedIndex {
                selectEditorItem(at: nextIndex)
                if selectedIndex == nextIndex { onEditorSelection?(nextIndex) }
            }
            if selectedIndex == nextIndex { editorShowsSelection = true }
        } else {
            editorShowsSelection = false
        }
    }

    private var isPreview: Bool { presentationMode == .editor && !allowsEditing }

    /// Puts hover and the raised Slot where the pointer is now. A Menu made
    /// again, as a page switch does, otherwise shows the model's selection
    /// raised wherever the pointer is.
    private func syncHoverWithPointer() {
        guard presentationMode == .editor, let window, dragOriginalSlots == nil, incomingBaseSlots == nil else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let over = bounds.contains(point) && visibleRect.contains(point) ? slotIndex(at: point) : nil
        if hoveredIndex != over {
            updateHover(at: over == nil ? nil : point)
        }
        if allowsEditing, over == nil || over != selectedIndex { editorShowsSelection = false }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        trackPointer(.mouseMoved)
        guard window != nil else { return }
        updateRaiseTargets()
        // After the update that put the new view in the window has finished.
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
            var value = slot.title
            if slot.isInherited {
                value = localized("\(slot.title), from the default Menu")
            } else if slot.isAppSpecific, let app = editorCentre.appName {
                value = localized("\(slot.title), only in \(app)")
            }
            if let missing = missingAccess(at: selectedIndex) { value += "\n" + missing.localizedDescription }
            setAccessibilityValue(value)
        } else {
            setAccessibilityValue(noSelectionAccessibilityValue)
        }
    }

    private var noSelectionAccessibilityValue: String {
        presentationMode == .runtime ? localized("No Menu Item selected") : localized("No Slot selected")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        finishSettledMotions()
        layers.update()
    }

    /// Off-screen renders, such as snapshots, draw the whole Menu here with
    /// the code its layers' pictures come from.
    override func draw(_ dirtyRect: NSRect) {
        layers.cutGlass()
        NSGraphicsContext.current?.saveGraphicsState()
        defer { NSGraphicsContext.current?.restoreGraphicsState() }
        NSBezierPath(rect: dirtyRect.intersection(bounds)).addClip()
        NSColor.clear.setFill()
        dirtyRect.fill()
        drawMenuContents()
        drawAlternateRing()
    }

    struct Look: Equatable {
        var palette: MenuPalette
        var accent: NSColor
        var glyphHue: CGFloat?
        var names: String
        var font: String
        var fontWeight: String
        var fontSize: String
        var centre: MenuEditorCentre
        var hubIsGlass: Bool
        var increasesContrast: Bool
    }

    var look: Look {
        var accent = editorAccentColor
        effectiveAppearance.performAsCurrentDrawingAppearance { accent = accent.usingColorSpace(.sRGB) ?? accent }
        let appearance = appearanceConfiguration
        return Look(palette: palette, accent: accent, glyphHue: hubGlassLook.sourceHue, names: appearance.menuItemNames,
                    font: appearance.font, fontWeight: appearance.fontWeight, fontSize: appearance.fontSize,
                    centre: editorCentre, hubIsGlass: hubIsGlass, increasesContrast: HostStyle.increaseContrast)
    }

    func has(_ part: MenuLayers.Part) -> Bool {
        switch part {
        case .glassShadow, .hub: return true
        case .glassShadowReach(let index), .key(let index), .keyShadow(let index), .gap(let index), .text(let index, _),
             .icon(let index, _), .badge(let index, _), .hint(let index), .alternateGlassShadow(let index, _):
            return slots.indices.contains(index)
        case .alternate(let index, let action, _):
            return slots.indices.contains(index) && slots[index].item?.alternateActions.indices.contains(action) == true
        }
    }

    func ringTransform(at index: Int) -> CATransform3D {
        var turn = slotArc(at: index).centre - at(.infinity) { slotArc(at: index).centre }
        turn -= turn.rounded()
        let reach = raise(for: layout), growth = (layout.outerRadius + raiseValue(at: index) * reach) / (layout.outerRadius + reach)
        return CATransform3DScale(CATransform3DMakeRotation(-turn * 2 * .pi, 0, 0, 1), growth, growth, 1)
    }

    func subject(of part: MenuLayers.Part) -> MenuLayers.Subject {
        switch part {
        case .glassShadow, .glassShadowReach, .keyShadow, .gap:
            return .init()
        case .key(let index):
            return .init(isEmpty: slots[index].isEmpty, outline: emptySlotOutline(at: index))
        case .text(let index, let raise):
            return .init(slot: slots[index], offersDrop: at(moment, raise: raise) { offersDrop(at: index) },
                         caption: index == presetIncomingIndex ? incomingCaption : nil)
        case .icon(let index, _), .badge(let index, _), .hint(let index), .alternate(let index, _, _),
             .alternateGlassShadow(let index, _):
            return .init(slot: slots[index])
        case .hub:
            return .init(cap: hubCap.map { ObjectIdentifier($0.subject) }, caption: hubLabel)
        }
    }

    func room(for part: MenuLayers.Part) -> NSRect {
        let s = Self.unit(layout), glassShadow = 34 * s, keyShadow = 36 * s
        func grown(_ rect: NSRect, _ margin: CGFloat) -> NSRect { rect.insetBy(dx: -margin, dy: -margin) }
        switch part {
        case .glassShadow:
            return grown(discRect, glassShadow)
        case .glassShadowReach(let index):
            return grown(keyPath(at: index).boundingBoxOfPath, glassShadow)
        case .alternateGlassShadow(let item, let raised):
            return grown(alternateRingBounds(of: item, raised: raised), glassShadow)
        case .key(let index), .gap(let index):
            return grown(keyPath(at: index).boundingBoxOfPath, 2)
        case .keyShadow(let index):
            return grown(keyPath(at: index).boundingBoxOfPath, keyShadow)
        case .text(let index, _):
            return labelLines(at: index).map { grown($0.rect, 6) }.reduce(.null) { $0.union($1) }
        case .icon(let index, _):
            return menuIcon(at: index).map { grown($0.rect, 2) } ?? .null
        case .badge(let index, _):
            return [showsAppBadge(at: index) ? appBadgeRect(at: index) : nil, accessMarkRect(at: index)]
                .compactMap { $0 }.map { grown($0, 4) }.reduce(.null) { $0.union($1) }
        case .hub:
            let circle = Self.hubCircle(using: layout, in: bounds)
            return grown(circle, 38 * s)
        case .hint(let index):
            return actionHint(at: index).map { grown($0.chip, Self.hintShadowReach + 2) } ?? .null
        case .alternate(let item, let action, let isRaised):
            return grown(alternateKeyPath(at: action, of: item, isRaised: isRaised).boundingBoxOfPath, isRaised ? keyShadow : 2)
        }
    }

    private func alternateRingBounds(of item: Int, raised: Int?) -> NSRect {
        (slots[item].item?.alternateActions ?? []).indices.map {
            alternateKeyPath(at: $0, of: item, isRaised: $0 == raised).boundingBoxOfPath
        }.reduce(.null) { $0.union($1) }
    }

    func draw(_ part: MenuLayers.Part) {
        switch part {
        case .glassShadow: drawGlassShadow(discPath)
        case .glassShadowReach(let index): drawGlassShadow(discPath.union(keyPath(at: index)))
        case .alternateGlassShadow(let item, let raised):
            var shape = discPath.union(keyPath(at: item))
            for action in (slots[item].item?.alternateActions ?? []).indices {
                shape = shape.union(alternateKeyPath(at: action, of: item, isRaised: action == raised))
            }
            drawGlassShadow(shape)
        case .key(let index): drawKey(at: index)
        case .keyShadow(let index): drawKeyShadow(keyPath(at: index), raise: 1)
        case .gap(let index): drawGap(at: index)
        case .text(let index, _): drawSlotText(at: index)
        case .icon(let index, _): drawSlotIcon(at: index)
        case .badge(let index, _): drawSlotBadge(at: index)
        case .hub:
            drawHub(using: layout, in: bounds)
            drawHubLabel(using: layout, in: bounds)
        case .hint(let index): drawActionHint(at: index)
        case .alternate(let item, let action, let isRaised): drawAlternateAction(action, of: item, isRaised: isRaised)
        }
    }

    func drawGlassShadow(beneath part: MenuLayers.Part) {
        switch part {
        case .glassShadowReach: drawGlassShadow(discPath)
        case .alternateGlassShadow(let item, _): drawGlassShadow(discPath.union(keyPath(at: item)))
        default: break
        }
    }

    private func drawAlternateRing() {
        guard let item = alternateRingItemIndex, let actions = slots[item].item?.alternateActions else { return }
        for action in actions.indices.sorted(by: { a, _ in a != selectedAlternateIndex }) {
            drawAlternateAction(action, of: item, isRaised: isAlternateRaised(action, of: item))
        }
    }

    private func drawAlternateAction(_ index: Int, of item: Int, isRaised hovered: Bool) {
        guard let action = slots[item].item?.alternateActions[index] else { return }
        let palette = self.palette
        let key = alternateKeyPath(at: index, of: item, isRaised: hovered)
        drawKey(key, raise: hovered ? 1 : 0, palette: palette)

        let opacity: CGFloat = action.isAvailable ? 1 : 0.4
        let icon = alternateRingIcon(at: index, of: item, isRaised: hovered)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(menuPath: key).addClip()
        if appearanceConfiguration.showsMenuItemNames {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byTruncatingTail
            let font = alternateRingFont()
            for line in alternateRingTitle(at: index, of: item, isRaised: hovered) {
                (line.text as NSString).draw(with: line.rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [
                    .font: font,
                    .foregroundColor: palette.label.withAlphaComponent(palette.label.alphaComponent * opacity),
                    .paragraphStyle: paragraph
                ])
            }
        }
        if let icon, let image = menuIconImage(for: icon) {
            let rect = appearanceConfiguration.showsMenuItemNames ? icon.rect
                : icon.rect.offsetBy(dx: 0, dy: -(Self.alternateRingIconGap / 2 + icon.rect.height / 2))
            drawFitted(image, in: rect, fraction: opacity)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        forgetIconImages()
        needsDisplay = true
        onGlassShapeChange?()
    }

    struct MenuPalette: Equatable {
        let isDark: Bool
        let keyTop: NSColor
        let keyBottom: NSColor
        let raisedTop: NSColor
        let raisedBottom: NSColor
        let label: NSColor
        let secondaryLabel: NSColor
        let hoverTint: NSColor
        let border: NSColor?
        var keyRim: [CGFloat]? = nil
        var keyHairline: NSColor? = nil
        static let hairlineWidth: CGFloat = 0.5

        func keyFill(raise: CGFloat) -> (top: NSColor, bottom: NSColor) {
            (keyTop.blended(withFraction: raise, of: raisedTop) ?? keyTop,
             keyBottom.blended(withFraction: raise, of: raisedBottom) ?? keyBottom)
        }

        static func make(dark: Bool, overGlass: Bool, liquid: Bool = false) -> MenuPalette {
            let key = HostGlass.key.fill(dark: dark)
            let raised = HostGlass.selectedKey.fill(dark: dark)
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

    var palette: MenuPalette {
        .make(dark: effectiveAppearance.isDark, overGlass: drawsOverGlass, liquid: usesLiquidGlass && drawsOverGlass)
    }

    var drawsOverGlass = false {
        didSet { if drawsOverGlass != oldValue { glassDidChange() } }
    }

    var usesLiquidGlass = false {
        didSet { if usesLiquidGlass != oldValue { glassDidChange() } }
    }

    private func glassDidChange() {
        needsDisplay = true
        onGlassShapeChange?()
    }

    var onGlassShapeChange: (() -> Void)?
    var glassCut: CALayer { layers.glassCut }

    var glassShape: CGPath {
        var shape = discPath
        for index in slots.indices where slotDragPlaceholderIndex != index && raiseValue(at: index) > 0.001 {
            shape = shape.union(keyPath(at: index))
        }
        for key in alternateKeyPaths { shape = shape.union(key) }
        return shape
    }

    var discPath: CGPath { CGPath(ellipseIn: discRect, transform: nil) }

    var alternateKeyPaths: [CGPath] {
        guard let itemIndex = alternateRingItemIndex, let actions = slots[itemIndex].item?.alternateActions else { return [] }
        return actions.indices.map { alternateKeyPath(at: $0, of: itemIndex, isRaised: isAlternateRaised($0, of: itemIndex)) }
    }

    func isAlternateRaised(_ action: Int, of item: Int) -> Bool {
        action == selectedAlternateIndex && slots[item].item?.alternateActions[action].isAvailable == true
    }

    private func alternateRing(of item: Int) -> AlternateRingLayout? {
        guard slots.indices.contains(item), let count = slots[item].item?.alternateActions.count, count > 0 else { return nil }
        return layout.alternateRing(itemIndex: item, actionCount: count)
    }

    private func alternateKeyPath(at action: Int, of item: Int, isRaised: Bool) -> CGPath {
        guard let ring = alternateRing(of: item) else { return CGMutablePath() }
        let s = Self.unit(layout)
        let range = ring.angleRange(for: action)
        return Self.keyPath(from: range.lowerBound, to: range.upperBound,
                            inner: Self.alternateRingVisibleInnerRadius(layout),
                            outer: isRaised ? ring.outerRadius + 14 * s : ring.outerRadius,
                            outerCorner: (isRaised ? 14 : 10) * s, innerCorner: 10 * s, gap: HostStyle.gutter * s,
                            center: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    private func drawGlassShadow(_ shape: CGPath) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let s = Self.unit(layout), dark = palette.isDark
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

    private func drawGlassRim(_ shape: CGPath, in context: CGContext, width: CGFloat, across span: CGRect,
                              alphas: [CGFloat]) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let rim = CGGradient(colorsSpace: space,
                                   colors: alphas.map { CGColor(colorSpace: space, components: [1, 1, 1, $0])! } as CFArray,
                                   locations: [0, 0.55, 1]) else { return }
        context.saveGState()
        context.addPath(shape)
        context.clip(using: .evenOdd)
        context.addPath(shape)
        context.setLineWidth(width * 2)
        context.replacePathWithStrokedPath()
        context.clip()
        context.drawLinearGradient(rim, start: CGPoint(x: span.midX, y: span.maxY), end: CGPoint(x: span.midX, y: span.minY),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }

    private func keyInnerRadius(_ menuLayout: RadialMenuLayout) -> CGFloat {
        hubIsGlass ? Self.hubRadius(menuLayout) + HostStyle.gutter * Self.unit(menuLayout) : menuLayout.innerRadius
    }

    var discRect: NSRect {
        NSRect(x: bounds.midX - layout.outerRadius, y: bounds.midY - layout.outerRadius,
               width: layout.outerRadius * 2, height: layout.outerRadius * 2)
    }

    static func unit(_ menuLayout: RadialMenuLayout) -> CGFloat { menuLayout.outerRadius / 213 }

    static func hubRadius(_ menuLayout: RadialMenuLayout) -> CGFloat {
        menuLayout.innerRadius + MenuAppearanceConfiguration.hubOverlap * unit(menuLayout)
    }

    private static func alternateRingVisibleInnerRadius(_ menuLayout: RadialMenuLayout) -> CGFloat {
        menuLayout.outerRadius * 241 / 213
    }

    func raise(for menuLayout: RadialMenuLayout) -> CGFloat {
        menuLayout.outerRadius * 18 / 213
    }

    private struct Raise {
        var spring: HostSpring
        var started: TimeInterval
        var settles: TimeInterval
        var reducesMotion = false
    }
    private var raises: [Int: Raise] = [:]
    private var pressedIndex: Int? {
        didSet { if pressedIndex != oldValue { updateRaiseTargets() } }
    }

    func raiseTarget(at index: Int) -> CGFloat {
        if index == presetIncomingIndex { return 1 }
        if index == pressedIndex { return 0.5 }
        return isRaised(index) ? 1 : 0
    }

    func raiseValue(at index: Int) -> CGFloat {
        if let askedRaise { return askedRaise }
        guard let raise = raises[index] else { return raiseTarget(at: index) }
        // The closed form only ever nears its target; a key at rest is at rest.
        guard moment < raise.settles else { return raise.spring.target }
        return raise.spring.state(after: CGFloat(moment - raise.started), reducesMotion: raise.reducesMotion).value
    }

    private func carryRaises(to order: [EditorMenuSlot]) {
        let now = CACurrentMediaTime(), places = editorSlots.enumerated().map { ($1.id, $0) }
        let before = Dictionary(uniqueKeysWithValues: places).compactMapValues { raises[$0] }
        raises = Dictionary(uniqueKeysWithValues: order.enumerated().map { index, slot in
            (index, before[slot.id] ?? Raise(spring: HostSpring(0, motion: .raise), started: now, settles: now))
        })
    }

    private func updateRaiseTargets() {
        let animates = window?.isVisible == true
        let now = CACurrentMediaTime()
        for index in slots.indices {
            let target = raiseTarget(at: index)
            var raise = raises[index] ?? Raise(spring: HostSpring(target, motion: .raise), started: now, settles: now)
            if raise.spring.target != target {
                raise.spring.step(CGFloat(now - raise.started))
                raise.spring.motion = target < raise.spring.value ? .settle : .raise
                raise.spring.target = target
                raise.started = now
                raise.settles = now + raise.spring.timeToSettle
                raise.reducesMotion = HostStyle.reduceMotion
            }
            if !animates {
                raise.spring.reset(to: target)
                raise.settles = now
            }
            raises[index] = raise
        }
        raises = raises.filter { slots.indices.contains($0.key) }
        scheduleSettling()
        onGlassShapeChange?()
        layoutEditButtons()
        needsDisplay = true
    }

    private var settling: Timer?

    var motionEnd: TimeInterval {
        var end = raises.values.map(\.settles).max() ?? 0
        if let slotMotionStarted, !slotArcOrigins.isEmpty { end = max(end, slotMotionStarted + slotMotionDuration) }
        if let hintShown, hintIndex != nil { end = max(end, hintShown + Self.hintFade) }
        return end
    }

    /// Close together where something turns quickly, so that Core Animation's
    /// straight lines between them keep within a tenth of a point.
    func motionMoments(from now: TimeInterval) -> [TimeInterval] {
        let end = motionEnd
        guard end - now > 0.002 else { return [now] }
        let latest = raises.values.filter { $0.settles > now }.map(\.started).max() ?? now
        let slotsEnd = slotArcOrigins.isEmpty ? 0 : (slotMotionStarted ?? now) + slotMotionDuration
        let fadeEnd = hintIndex == nil ? 0 : (hintShown ?? 0) + Self.hintFade
        let stops = raises.values.filter(\.reducesMotion).map(\.settles) + [slotsEnd, fadeEnd]
        var moments = [now], moment = now
        while moment < end {
            var step = min(exp(8 * (moment - latest)) / 144, 0.05)
            if moment < slotsEnd { step = min(step, 1 / 90) }
            if moment < fadeEnd { step = min(step, 1 / 60) }
            let stop = stops.filter { $0 > moment + 0.0005 }.min() ?? end
            moment = min(moment + step, stop, end)
            moments.append(moment)
        }
        return moments
    }

    func isSlotMoving(at index: Int, after now: TimeInterval) -> Bool {
        if let raise = raises[index], raise.settles - now > 0.002 { return true }
        return slotArcOrigin(at: index) != nil && now < (slotMotionStarted ?? now) + slotMotionDuration
    }

    private func scheduleSettling() {
        settling?.invalidate()
        settling = nil
        let wait = motionEnd - CACurrentMediaTime()
        guard wait > 0 else { return }
        settling = after(wait) { menu in
            menu.settling = nil
            menu.finishSettledMotions()
            menu.layoutEditButtons()
            menu.needsDisplay = true
        }
    }

    private func finishSettledMotions() {
        guard let slotMotionStarted, CACurrentMediaTime() >= slotMotionStarted + slotMotionDuration else { return }
        stopSlotMotion()
    }

    @discardableResult
    private func after(_ seconds: TimeInterval, _ work: @escaping (RadialMenuView) -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            if let self { work(self) }
        }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
        return timer
    }

    private var keysFromTheGround: [Int] {
        let raised = slots.indices.filter { $0 != slotDragPlaceholderIndex }.map { (index: $0, raise: raiseValue(at: $0)) }
        return raised.filter { $0.raise <= 0.001 }.map(\.index)
            + raised.filter { $0.raise > 0.001 }.sorted { $0.raise < $1.raise }.map(\.index)
    }

    private func drawMenuContents() {
        if hubIsGlass { drawGlassShadow(glassShape) }
        if let index = slotDragPlaceholderIndex { drawGap(at: index) }
        let keys = keysFromTheGround
        for index in keys { drawKey(at: index) }
        if let index = presetIncomingIndex, slots.indices.contains(index) { drawIncomingRing(at: index) }
        for index in keys { drawSlotLabel(at: index) }
        drawHub(using: layout, in: bounds)
        drawHubLabel(using: layout, in: bounds)
        if let index = hintSlot { drawActionHint(at: index, lift: hintLift(at: index)) }
    }

    private func drawGap(at index: Int) {
        let path = NSBezierPath(menuPath: at(.infinity, raise: 0) { keyPath(at: index) }), dark = palette.isDark
        NSColor(white: 1, alpha: dark ? 0.04 : 0.12).setFill()
        path.fill()
        NSColor(white: 1, alpha: dark ? 0.42 : 0.95).setStroke()
        path.lineWidth = 1
        path.setLineDash([5, 4], count: 2, phase: 0)
        path.stroke()
    }

    private func drawIncomingRing(at index: Int) {
        let path = NSBezierPath(menuPath: keyPath(at: index))
        incomingRingFill.setFill()
        path.fill()
        editorAccentColor.setStroke()
        path.lineWidth = Self.incomingRingWidth
        path.stroke()
    }

    static let incomingRingWidth: CGFloat = 2
    var incomingRingFill: NSColor { editorAccentColor.withAlphaComponent(palette.isDark ? 0.24 : 0.06) }

    private func isRaised(_ index: Int) -> Bool {
        guard selectedIndex == index else { return false }
        return presentationMode != .editor || !allowsEditing || editorShowsSelection
    }

    private func drawKey(at index: Int) {
        let raise = raiseValue(at: index), palette = self.palette, key = keyPath(at: index)
        drawKey(key, raise: raise, palette: palette)
        if showsHoverTint(at: index) {
            palette.hoverTint.setFill()
            NSBezierPath(menuPath: key).fill()
        }
        if let colour = emptySlotOutline(at: index) {
            let outline = NSBezierPath(menuPath: keyPath(at: index, inset: emptySlotInset))
            colour.setStroke()
            outline.lineWidth = 1
            outline.setLineDash(Self.emptySlotDash, count: 2, phase: 0)
            outline.stroke()
        }
    }

    func showsHoverTint(at index: Int) -> Bool {
        presentationMode == .editor && hoveredIndex == index && raiseTarget(at: index) == 0 && raiseValue(at: index) < 0.5
    }

    func emptySlotOutline(at index: Int) -> NSColor? {
        guard slots[index].isEmpty, presentationMode == .editor else { return nil }
        return hoveredIndex == index || selectedIndex == index ? editorAccentColor.withAlphaComponent(0.7)
            : palette.secondaryLabel.withAlphaComponent(0.4)
    }

    static let emptySlotDash: [CGFloat] = [5, 4]
    var emptySlotInset: CGFloat { 6 * Self.unit(layout) }

    private func drawKey(_ key: CGPath, raise: CGFloat, palette: MenuPalette) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if raise > 0.001 { drawKeyShadow(key, raise: raise) }
        let path = NSBezierPath(menuPath: key)
        let (top, bottom) = palette.keyFill(raise: raise)
        context.saveGState()
        NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: -90)
        context.restoreGState()
        if let rim = palette.keyRim {
            drawGlassRim(key, in: context, width: 1, across: discRect, alphas: rim)
        }
        if let hairline = palette.keyHairline {
            hairline.setStroke()
            path.lineWidth = MenuPalette.hairlineWidth
            path.stroke()
        }
        if let border = palette.border {
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private func drawKeyShadow(_ key: CGPath, raise: CGFloat) {
        let s = Self.unit(layout), path = NSBezierPath(menuPath: key)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let outside = NSBezierPath(rect: bounds.insetBy(dx: -200, dy: -200))
        outside.append(path)
        outside.windingRule = .evenOdd
        outside.addClip()
        for shadow in HostGlass.selectedKey.shadows(dark: palette.isDark) {
            let castShadow = NSShadow()
            castShadow.shadowColor = shadow.color.withAlphaComponent(shadow.color.alphaComponent * raise * 0.7)
            castShadow.shadowBlurRadius = shadow.blur * s
            castShadow.shadowOffset = NSSize(width: 0, height: -shadow.y * s)
            NSGraphicsContext.saveGraphicsState()
            castShadow.set()
            NSColor.black.setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    func keyPath(at index: Int, inset: CGFloat = 0) -> CGPath {
        let s = Self.unit(layout), arc = slotArc(at: index), raise = raiseValue(at: index)
        return Self.keyPath(from: (arc.centre - arc.width / 2) * 2 * .pi, to: (arc.centre + arc.width / 2) * 2 * .pi,
                            inner: keyInnerRadius(layout) + inset,
                            outer: layout.outerRadius + raise * self.raise(for: layout) - inset,
                            outerCorner: (HostStyle.Radius.key + 6 * raise) * s,
                            innerCorner: HostStyle.Radius.keyInner * s,
                            gap: HostStyle.gutter * s + inset * 2, center: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    /// Every key short of the full ring must have the same number of path
    /// elements, whatever its span, or Core Animation cannot turn one into
    /// another. None may have no length: Core Animation loses a corner beside
    /// one that does.
    static func keyPath(from a0: CGFloat, to a1: CGFloat, inner rIn: CGFloat, outer rOut: CGFloat,
                        outerCorner: CGFloat, innerCorner: CGFloat, gap: CGFloat, center c: CGPoint) -> CGPath {
        let path = CGMutablePath()
        if a1 - a0 >= 2 * .pi - 0.0001 {
            path.addEllipse(in: CGRect(x: c.x - rOut, y: c.y - rOut, width: rOut * 2, height: rOut * 2))
            path.addEllipse(in: CGRect(x: c.x - rIn, y: c.y - rIn, width: rIn * 2, height: rIn * 2))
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
        let quarter = CGFloat.pi / 2
        let ao0 = a0 + so, ao1 = a1 - so, ai0 = a0 + si, ai1 = a1 - si
        let first = CGPoint(x: c.x + rOut * cos(quarter - ao0), y: c.y + rOut * sin(quarter - ao0))
        func arc(_ centre: CGPoint, _ radius: CGFloat, from start: CGFloat, by sweep: CGFloat, pieces: Int,
                 afterEdge: Bool = false, closes: Bool = false) {
            let step = sweep / CGFloat(pieces), reach = radius * 4 / 3 * tan(step / 4)
            func at(_ angle: CGFloat) -> CGPoint { CGPoint(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle)) }
            if path.isEmpty { path.move(to: at(start)) } else if afterEdge { path.addLine(to: at(start)) }
            for piece in 0..<pieces {
                let from = start + step * CGFloat(piece), to = from + step
                let p = at(from), q = closes && piece == pieces - 1 ? first : at(to)
                path.addCurve(to: q, control1: CGPoint(x: p.x - reach * sin(from), y: p.y + reach * cos(from)),
                              control2: CGPoint(x: q.x + reach * sin(to), y: q.y - reach * cos(to)))
            }
        }
        arc(c, rOut, from: quarter - ao0, by: ao0 - ao1, pieces: 4)
        arc(point(ro, ao1), kO, from: quarter - ao1, by: -(quarter + so), pieces: 2)
        arc(point(ri, ai1), kI, from: -a1, by: si - quarter, pieces: 2, afterEdge: true)
        arc(c, rIn, from: quarter - ai1, by: ai1 - ai0, pieces: 4)
        arc(point(ri, ai0), kI, from: -quarter - ai0, by: si - quarter, pieces: 2)
        arc(point(ro, ao0), kO, from: .pi - a0, by: -(quarter + so), pieces: 2, afterEdge: true, closes: true)
        path.closeSubpath()
        return path
    }

    private func drawHub(using menuLayout: RadialMenuLayout, in canvas: NSRect) {
        let center = CGPoint(x: canvas.midX, y: canvas.midY)
        let radius = Self.hubRadius(menuLayout)
        let s = Self.unit(menuLayout)
        let circle = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                                 width: radius * 2, height: radius * 2))
        let palette = self.palette
        let cap = hubCap
        let glass = hubIsGlass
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

    private func drawCap(_ cap: HubCap?, in context: CGContext, square: CGRect, fillOpacity: CGFloat = 1) {
        let center = CGPoint(x: square.midX, y: square.midY)
        let radius = square.width / 2
        let glass = fillOpacity < 1
        context.saveGState()
        context.setAlpha(fillOpacity)
        defer { context.restoreGState() }
        switch cap?.isWholeBody == true ? nil : cap?.fill {
        case .solid(let colour)?:
            context.setFillColor(colour)
            context.fill(square)
        case .linear(let stops, let start, let end)?:
            let colours = stops.map(\.color) as CFArray
            let locations = stops.map(\.location)
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colours,
                                         locations: locations) {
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

    var hubIsGlass: Bool { drawsOverGlass && !HostStyle.reduceTransparency }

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
        guard let cap, !cap.isWholeBody, let tint = Self.averageColour(of: cap.fill) else {
            return HubGlassLook(depth: 0, sourceHue: sourceHue)
        }
        let subject = Self.meanLuminance(of: cap.subject), fill = Self.luminance(of: tint)
        return HubGlassLook(depth: Self.hubTintDepth(subject: subject, fill: fill, dark: dark), sourceHue: sourceHue)
    }

    static func hubTintDepth(subject: CGFloat, fill: CGFloat, dark: Bool) -> CGFloat {
        let lighter = subject > fill
        let base: CGFloat = lighter ? 0.85 : (dark ? 0.72 : 0.65)
        let behind: CGFloat = lighter ? 0.94 : 0.04
        let target = lighter ? (subject + 0.05) / 3 - 0.05 : 3 * (subject + 0.05) - 0.05
        let short = lighter ? behind > target : behind < target
        let reachable = (max(subject, fill) + 0.05) / (min(subject, fill) + 0.05) >= 3
        guard short, reachable, abs(behind - fill) > 0.01 else { return base }
        return min(0.94, max(base, (behind - target) / (behind - fill)))
    }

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

    private static func luminance(of colour: NSColor) -> CGFloat {
        guard let rgb = colour.usingColorSpace(.sRGB) else { return 0 }
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }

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

    private static func hubSubjectRect(radius: CGFloat, center: CGPoint, fallback: Bool) -> NSRect {
        let side = (fallback ? 1.25 : 1.4) * radius
        return NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    private static let capCache = HubCapCache()
    private static var spinnetCap: HubCap? = HubCapExtractor.spinnet()
    private var editorCapSource: (image: NSImage, cap: HubCap)?

    var hubCap: HubCap? {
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

    private func appOverrideTag(for slot: MenuSlotPresentation) -> String? {
        guard presentationMode == .editor, let app = editorCentre.appName else { return nil }
        if slot.isInherited { return localized("Default") }
        if slot.isAppSpecific, slot.isEmpty { return localized("Empty in \(app)") }
        return nil
    }

    private static func tagFont(_ menuLayout: RadialMenuLayout) -> NSFont {
        NSFont.systemFont(ofSize: max(9, 10.5 * unit(menuLayout)), weight: .bold)
    }

    private static func tagHeight(_ menuLayout: RadialMenuLayout) -> CGFloat {
        ceil(("Default" as NSString).size(withAttributes: [.font: tagFont(menuLayout)]).height) + 1 // Not localized: measures a line
    }

    private func appBadgeRect(at index: Int) -> NSRect? {
        guard let icon = titleDrawingMetrics(at: index).iconRect else { return nil }
        let side = 15 * Self.unit(layout)
        return NSRect(x: icon.maxX - side * 0.55, y: icon.maxY - side * 0.6, width: side, height: side)
    }

    private func drawAppBadge(in badge: NSRect) {
        guard let icon = editorCentre.icon else { return }
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.2)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        icon.draw(in: badge, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }

    var hintSlot: Int? {
        guard presentationMode == .runtime || allowsEditing, alternateRingItemIndex == nil, !isDragUnderWay,
              let index = selectedIndex, slots.indices.contains(index), slots[index].item != nil else { return nil }
        return index
    }

    func hintLift(at index: Int) -> CGFloat {
        let raise = min(max(raiseValue(at: index), 0), 1)
        guard presentationMode == .runtime else { return raise }
        guard hintIndex == index, let hintShown else { return 0 }
        guard moment != .infinity else { return raise }
        let t = min(1, max(0, CGFloat((moment - hintShown) / Self.hintFade)))
        return min(raise, 1 - (1 - t) * (1 - t))
    }

    private func actionHint(at index: Int) -> (text: NSAttributedString, chip: NSRect)? {
        guard let item = slots[index].item else { return nil }
        let isEditor = presentationMode == .editor, palette = self.palette
        let s = max(0.75, Self.unit(layout))
        let text = NSMutableAttributedString(string: item.primaryAction.title, attributes: [
            .font: NSFont.systemFont(ofSize: (isEditor ? 13 : 14) * s, weight: isEditor ? .semibold : .medium),
            .foregroundColor: palette.label
        ])
        let alternates = item.alternateActions.count
        if isEditor, alternates > 0 {
            let count = alternates == 1 ? localized("1 Alternate Action") : localized("\(alternates) Alternate Actions")
            text.append(NSAttributedString(string: "  · " + count, attributes: [
                .font: NSFont.systemFont(ofSize: 12 * s, weight: .medium),
                .foregroundColor: palette.secondaryLabel
            ]))
        }
        let size = text.size()
        let chip = NSSize(width: ceil(size.width) + 28 * s, height: ceil(size.height) + 14 * s)
        return (text, hintRect(size: chip, at: index, using: layout, in: bounds))
    }

    private func drawActionHint(at index: Int, lift: CGFloat = 1) {
        guard lift > 0.01, let (text, rect) = actionHint(at: index), let context = NSGraphicsContext.current?.cgContext else { return }
        let dark = palette.isDark, size = text.size()
        let shape = NSBezierPath(roundedRect: rect, xRadius: HostStyle.Radius.chip, yRadius: HostStyle.Radius.chip)
        context.saveGState()
        context.setAlpha(lift)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: dark ? 0.45 : 0.18)
        shadow.shadowBlurRadius = Self.hintShadow.blur
        shadow.shadowOffset = NSSize(width: 0, height: -Self.hintShadow.drop)
        shadow.set()
        (dark ? NSColor(srgbRed: 48 / 255, green: 52 / 255, blue: 70 / 255, alpha: 0.94) : NSColor(white: 1, alpha: 0.94)).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        text.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private static let hintShadow = (blur: CGFloat(10), drop: CGFloat(6))
    static var hintShadowReach: CGFloat { hintShadow.blur + hintShadow.drop }

    static func roomForHint(in canvas: CGFloat) -> CGFloat {
        let half = canvas / 2 - hintShadowReach - 2
        return max(1, 2 * half * 213 / (213 + 18 + 30 + 16))
    }

    func hintRect(size chip: NSSize, at index: Int, using menuLayout: RadialMenuLayout, in canvas: NSRect) -> NSRect {
        let s = Self.unit(menuLayout)
        let centre = CGPoint(x: canvas.midX, y: canvas.midY)
        let radius = menuLayout.outerRadius + raise(for: menuLayout) + 30 * s
        let keepOut = menuLayout.outerRadius + raise(for: menuLayout) + 6 * s
        let area = bounds.insetBy(dx: Self.hintShadowReach, dy: Self.hintShadowReach)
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

    static let runtimeHintDelay: TimeInterval = 0.8
    static let hintFade: TimeInterval = 0.18
    private var hintDelayTimer: Timer?
    private var hintIndex: Int?
    private var hintShown: TimeInterval?

    private func scheduleRuntimeHint() {
        guard presentationMode == .runtime else { return }
        hintDelayTimer?.invalidate()
        hintDelayTimer = nil
        if hintIndex != nil, hintIndex != selectedIndex {
            hintIndex = nil
            needsDisplay = true
        }
        guard let index = selectedIndex, slots.indices.contains(index), slots[index].item != nil,
              hintIndex != index else { return }
        guard window?.isVisible == true else {
            hintIndex = index
            hintShown = 0
            return
        }
        hintDelayTimer = after(Self.runtimeHintDelay) { $0.revealRuntimeHint(at: index) }
    }

    private func revealRuntimeHint(at index: Int) {
        hintDelayTimer = nil
        guard selectedIndex == index else { return }
        hintIndex = index
        hintShown = HostStyle.reduceMotion ? 0 : CACurrentMediaTime()
        scheduleSettling()
        needsDisplay = true
    }

    private func drawFitted(_ image: NSImage, in rect: NSRect, fraction: CGFloat = 1) {
        let size = image.size
        let fit = min(rect.width / max(size.width, 1), rect.height / max(size.height, 1), 1)
        image.draw(in: NSRect(x: rect.midX - size.width * fit / 2, y: rect.midY - size.height * fit / 2,
                              width: size.width * fit, height: size.height * fit),
                   from: .zero, operation: .sourceOver, fraction: fraction)
    }

    func labelOpacity(at index: Int) -> CGFloat {
        let room = min(1, slotArc(at: index).width * CGFloat(max(slots.count, 1)))
        return room > 0.3 ? pow((room - 0.3) / 0.7, 2) : 0
    }

    private func drawSlotLabel(at index: Int) {
        let opacity = labelOpacity(at: index)
        guard opacity > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setAlpha(opacity)
        drawSlotText(at: index)
        drawSlotIcon(at: index)
        drawSlotBadge(at: index)
        context.restoreGState()
    }

    private func drawSlotIcon(at index: Int) {
        guard let icon = menuIcon(at: index), let image = menuIconImage(for: icon) else { return }
        drawFitted(image, in: icon.rect)
    }

    func showsAppBadge(at index: Int) -> Bool {
        presentationMode == .editor && editorCentre.appName != nil && editorCentre.icon != nil
            && slots[index].isAppSpecific && !slots[index].isEmpty && index != presetIncomingIndex
    }

    func showsBadge(at index: Int) -> Bool { showsAppBadge(at: index) || missingAccess(at: index) != nil }

    func missingAccess(at index: Int) -> ActionUnavailableReason? {
        guard presentationMode == .editor, allowsEditing, slots.indices.contains(index), index != presetIncomingIndex else { return nil }
        return slots[index].item?.missingAccess?.reason
    }

    func accessMarkRect(at index: Int) -> NSRect? {
        guard missingAccess(at: index) != nil, let icon = titleDrawingMetrics(at: index).iconRect else { return nil }
        let side = 14 * Self.unit(layout)
        return NSRect(x: showsAppBadge(at: index) ? icon.minX - side * 0.45 : icon.maxX - side * 0.55,
                      y: icon.maxY - side * 0.6, width: side, height: side)
    }

    private func drawSlotBadge(at index: Int) {
        if showsAppBadge(at: index), let badge = appBadgeRect(at: index) { drawAppBadge(in: badge) }
        if let mark = accessMarkRect(at: index) {
            NSColor.white.setFill()
            NSBezierPath(ovalIn: mark.insetBy(dx: mark.width * 0.2, dy: mark.height * 0.2)).fill()
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            LucideIcon.circleAlert.solid.draw(at: CGPoint(x: mark.midX, y: mark.midY), size: mark.width,
                                                color: HostStyle.Status.needsAttention, in: context)
        }
    }

    private struct LabelLine {
        let text: NSString
        let attributes: [NSAttributedString.Key: Any]
        let rect: NSRect
        var truncates = false

        func draw() {
            guard truncates else { return text.draw(at: rect.origin, withAttributes: attributes) }
            text.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes)
        }
    }

    private func labelLines(at index: Int) -> [LabelLine] {
        let slot = slots[index], palette = self.palette
        let metrics = titleDrawingMetrics(at: index)
        var lines: [LabelLine] = []
        if appearanceConfiguration.showsMenuItemNames, let item = slot.item {
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = .center
            paragraphStyle.lineBreakMode = .byTruncatingTail
            let opacity: CGFloat = item.primaryAction.isAvailable ? 1 : 0.4
            var attributes: [NSAttributedString.Key: Any] = [
                .font: metrics.layout.font,
                .paragraphStyle: paragraphStyle,
                .foregroundColor: palette.label.withAlphaComponent(palette.label.alphaComponent * opacity)
            ]
            attributes[.shadow] = HostStyle.glassTextShadow(dark: palette.isDark)
            for (row, text) in metrics.layout.lines.enumerated() {
                let rect = NSRect(x: metrics.rect.minX, y: metrics.rect.maxY - metrics.layout.lineHeight * CGFloat(row + 1),
                                  width: metrics.rect.width, height: metrics.layout.lineHeight)
                lines.append(LabelLine(text: text as NSString, attributes: attributes, rect: rect, truncates: true))
            }
        }
        func line(_ text: String, _ attributes: [NSAttributedString.Key: Any], centredAt x: CGFloat,
                  bottom: (CGFloat) -> CGFloat) -> LabelLine {
            let size = (text as NSString).size(withAttributes: attributes)
            return LabelLine(text: text as NSString, attributes: attributes,
                             rect: NSRect(x: x - size.width / 2, y: bottom(size.height), width: size.width, height: size.height))
        }
        if index == presetIncomingIndex, let caption = incomingCaption {
            lines.append(line(caption, [
                .font: NSFont.systemFont(ofSize: max(9, 10.5 * Self.unit(layout)), weight: .semibold),
                .foregroundColor: editorAccentColor
            ], centredAt: metrics.rect.midX) { metrics.rect.minY - 2 - $0 })
            return lines
        }
        if let tag = appOverrideTag(for: slot) {
            let above = slot.isEmpty ? CGRect(origin: metrics.point, size: .zero).insetBy(dx: 0, dy: -6) : metrics.rect
            lines.append(line(tag, [.font: Self.tagFont(layout), .foregroundColor: palette.secondaryLabel],
                              centredAt: above.midX) { above.minY - $0 - 1 })
        }
        if offersDrop(at: index) {
            lines.append(line(localized("DROP HERE"), [
                .font: appearanceConfiguration.titleFont(ofSize: max(9, 10 * Self.unit(layout)), weight: .bold),
                .foregroundColor: editorAccentColor
            ], centredAt: metrics.point.x) { metrics.point.y - $0 / 2 })
        }
        return lines
    }

    private func offersDrop(at index: Int) -> Bool {
        takesDrags && slots[index].isEmpty && (selectedIndex == index || askedRaise == 1)
    }

    private func drawSlotText(at index: Int) {
        labelLines(at: index).forEach { $0.draw() }
    }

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
        let available = max(Self.hubCircle(using: menuLayout, in: canvas).width - 2 * Self.hubLabelInset, 0)
        let width = min(size.width, available)
        let rect = NSRect(x: center.x - width / 2, y: center.y - size.height / 2, width: width, height: size.height)
        return (text, attributes, rect, width < size.width)
    }

    private static let hubLabelInset: CGFloat = 4

    var hubLabelTruncates: Bool? {
        hubLabelLayout(using: layout, in: bounds)?.truncates
    }

    func showCurrentApp(_ app: CurrentApp?, icon: NSImage?) {
        guard presentationMode == .runtime else { return }
        currentApp = app
        currentAppIcon = app == nil ? nil : icon
        setAccessibilityLabel(app.map { localized("Spinnet Menu for \($0.name)") } ?? localized("Spinnet Menu"))
        hubAccessibilityElement.setAccessibilityLabel(app?.name ?? "Spinnet")
        hubAccessibilityElement.setAccessibilityRole(currentAppIcon == nil ? .staticText : .image)
        needsDisplay = true
    }

    func showEditorCentre(_ centre: MenuEditorCentre) {
        guard presentationMode == .editor, centre != editorCentre else { return }
        editorCentre = centre
        setAccessibilityLabel(centre.appName.map { localized("Editor Mode Menu for \($0)") } ?? localized("Editor Mode Menu"))
        needsDisplay = true
    }

    var hubShowsSpinnet: Bool {
        switch presentationMode {
        case .editor: return editorCentre.appName == nil
        case .runtime: return currentApp == nil || currentAppIcon == nil
        }
    }

    var hubRadius: CGFloat { Self.hubRadius(layout) }

    var hubLabel: String? {
        guard presentationMode == .editor, let name = editorCentre.appName, editorCentre.icon == nil else { return nil }
        return name
    }

    var hubIconRect: NSRect? {
        hubIconRect(using: layout, in: bounds)
    }

    var hubIconSide: CGFloat? {
        presentationMode == .runtime ? Self.hubIconSquare(using: layout, in: bounds).width : nil
    }

    private func hubIconRect(using menuLayout: RadialMenuLayout, in canvas: NSRect) -> NSRect? {
        guard hubIcon != nil else { return nil }
        return Self.hubIconSquare(using: menuLayout, in: canvas)
    }

    private var hubIcon: NSImage? {
        switch presentationMode {
        case .editor: return editorCentre.icon
        case .runtime: return currentApp == nil ? nil : currentAppIcon
        }
    }

    private static func hubCircle(using menuLayout: RadialMenuLayout, in canvas: NSRect) -> NSRect {
        let radius = hubRadius(menuLayout)
        return NSRect(x: canvas.midX - radius, y: canvas.midY - radius, width: radius * 2, height: radius * 2)
    }

    static func largestEditorHubIconSide(canvasDiameter: CGFloat) -> CGFloat {
        let outerRadius = max((canvasDiameter - 2 * RadialMenuLayout.defaultOverlayPadding) / 2, 1)
        let largest = MenuAppearanceConfiguration(hubSize: MenuAppearanceConfiguration.hubSizeRange.upperBound)
        let layout = largest.layout(slotCount: 1)
        return hubIconSide(radius: hubRadius(layout) * outerRadius / layout.outerRadius)
    }

    private static func hubIconSide(radius: CGFloat) -> CGFloat {
        (radius * 1.4).rounded(.down)
    }

    private static func hubIconSquare(using menuLayout: RadialMenuLayout, in canvas: NSRect) -> NSRect {
        let side = hubIconSide(radius: hubRadius(menuLayout))
        return NSRect(x: canvas.midX - side / 2, y: canvas.midY - side / 2, width: side, height: side)
    }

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

    func menuTitleRect(at index: Int) -> NSRect {
        guard slots.indices.contains(index) else { return .zero }
        return titleDrawingMetrics(at: index).rect
    }

    func menuIcon(at index: Int) -> MenuIconDrawing? {
        guard slots.indices.contains(index) else { return nil }
        return menuIcon(at: index, metrics: titleDrawingMetrics(at: index))
    }

    private func menuIcon(at index: Int, metrics: MenuTitleDrawingMetrics) -> MenuIconDrawing? {
        let slot = slots[index]
        guard let item = slot.item, let rect = metrics.iconRect else { return nil }
        let isDimmed = !item.primaryAction.isAvailable
        return iconDrawing(item.icon, in: rect, colour: glyphColour(dimmed: isDimmed), isDimmed: isDimmed)
    }

    private func glyphColour(dimmed: Bool) -> NSColor {
        var accent = editorAccentColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            accent = editorAccentColor.usingColorSpace(.sRGB) ?? editorAccentColor
        }
        let colour = MenuColourTone.glyphColour(accent: accent, tone: MenuColourTone.glyphTone(dark: palette.isDark),
                                                towardsHue: hubGlassLook.sourceHue)
        return dimmed ? colour.withAlphaComponent(0.4) : colour
    }

    private func iconDrawing(_ icon: MenuItemIcon, in rect: NSRect, colour: NSColor, isDimmed: Bool) -> MenuIconDrawing {
        let colour = icon.color.map { HostStyle.color($0) } ?? colour
        var resolved = colour
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolved = colour.usingColorSpace(.sRGB) ?? colour
        }
        if icon.color != nil, isDimmed { resolved = resolved.withAlphaComponent(0.4) }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let pictureURL = icon.picture.flatMap { picture in
            (isDark ? picture.darkURL : nil) ?? picture.url
        }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        let isTemplate = pictureURL != nil && icon.picture?.isTemplate == true
        return MenuIconDrawing(
            symbolName: icon.drawable.symbolName, rect: rect, color: resolved,
            pictureURL: pictureURL, picture: pictureURL == nil ? nil : icon.picture, isDark: isDark, isTemplate: isTemplate,
            opacity: pictureURL != nil && !isTemplate && isDimmed ? 0.4 : 1, lucide: icon.lucide
        )
    }

    func alternateRingIcon(at actionIndex: Int) -> MenuIconDrawing? {
        guard let item = alternateRingItemIndex,
              slots[item].item?.alternateActions.indices.contains(actionIndex) == true else { return nil }
        return alternateRingIcon(at: actionIndex, of: item, isRaised: isAlternateRaised(actionIndex, of: item))
    }

    private func alternateRingIcon(at actionIndex: Int, of item: Int, isRaised hovered: Bool) -> MenuIconDrawing? {
        guard let actions = slots[item].item?.alternateActions, let ring = alternateRing(of: item) else { return nil }
        let action = actions[actionIndex]
        var location = alternateRingLabelCentre(at: actionIndex, in: ring, isRaised: hovered)
        if appearanceConfiguration.showsMenuItemNames, let offset = alternateRingLabel(at: actionIndex, of: item)?.offset {
            location.x += offset.dx
            location.y += offset.dy
        }
        let side = Self.alternateRingIconSide(for: layout)
        let rect = NSRect(x: location.x - side / 2, y: location.y + Self.alternateRingIconGap / 2,
                          width: side, height: side)
        return iconDrawing(action.icon, in: rect, colour: glyphColour(dimmed: !action.isAvailable),
                           isDimmed: !action.isAvailable)
    }

    private func alternateRingLabelCentre(at action: Int, in ring: AlternateRingLayout, isRaised: Bool) -> CGPoint {
        let range = ring.angleRange(for: action), mid = (range.lowerBound + range.upperBound) / 2
        let radius = (Self.alternateRingVisibleInnerRadius(layout) + ring.outerRadius) / 2 + (isRaised ? 7 * Self.unit(layout) : 0)
        return CGPoint(x: bounds.midX + sin(mid) * radius, y: bounds.midY + cos(mid) * radius)
    }

    struct AlternateRingLabel {
        struct Line {
            let text: String
            let rect: NSRect
        }
        var offset = CGVector.zero
        var lines: [Line] = []
    }

    struct AlternateRingLabelKey: Hashable {
        let title: String, font: NSFont, slot: Int, slotCount: Int, action: Int, actionCount: Int, outerRadius: CGFloat
    }

    private func alternateRingFont() -> NSFont {
        appearanceConfiguration.titleFont(ofSize: max(9, 12 * Self.unit(layout)), weight: .semibold)
    }

    func alternateRingTitle(at action: Int, of item: Int, isRaised: Bool) -> [AlternateRingLabel.Line] {
        guard let ring = alternateRing(of: item), let label = alternateRingLabel(at: action, of: item) else { return [] }
        let centre = alternateRingLabelCentre(at: action, in: ring, isRaised: isRaised)
        return label.lines.map { .init(text: $0.text, rect: $0.rect.offsetBy(dx: centre.x, dy: centre.y)) }
    }

    private func alternateRingLabel(at action: Int, of item: Int) -> AlternateRingLabel? {
        guard let ring = alternateRing(of: item), let actions = slots[item].item?.alternateActions,
              actions.indices.contains(action) else { return nil }
        let font = alternateRingFont()
        let cacheKey = AlternateRingLabelKey(title: actions[action].title, font: font, slot: item, slotCount: slots.count,
                                             action: action, actionCount: actions.count, outerRadius: layout.outerRadius)
        if let label = alternateRingLabelCache[cacheKey] { return label }
        if alternateRingLabelCache.count > 256 { alternateRingLabelCache.removeAll(keepingCapacity: true) }

        let unit = Self.unit(layout), gap = Self.alternateRingIconGap / 2, side = Self.alternateRingIconSide(for: layout)
        let height = ceil(font.ascender - font.descender + font.leading)
        let centre = alternateRingLabelCentre(at: action, in: ring, isRaised: false)
        let key = alternateKeyPath(at: action, of: item, isRaised: false)
        func row(_ index: Int, width: CGFloat, at offset: CGVector) -> NSRect {
            NSRect(x: offset.dx - width / 2, y: offset.dy - gap - height * CGFloat(index + 1), width: width, height: height)
        }
        func fits(_ rect: NSRect, margin: CGFloat) -> Bool {
            [rect.minY, rect.maxY].allSatisfy { y in
                [rect.minX - margin, rect.midX, rect.maxX + margin].allSatisfy { x in
                    key.contains(CGPoint(x: centre.x + x, y: centre.y + y))
                }
            }
        }
        func fitsLine(_ line: NSRect, margin: CGFloat) -> Bool {
            fits(line.insetBy(dx: 0, dy: (font.ascender - font.capHeight) / 2), margin: margin)
        }
        func fitsIcon(at offset: CGVector) -> Bool {
            fits(NSRect(x: offset.dx - side / 2, y: offset.dy + gap, width: side, height: side), margin: 2 * unit)
        }
        func label(_ lines: [String], widths: [CGFloat], at offset: CGVector) -> AlternateRingLabel {
            AlternateRingLabel(offset: offset, lines: lines.indices.map { .init(text: lines[$0], rect: row($0, width: widths[$0], at: offset)) })
        }

        let candidates = MenuTitleLayoutEngine.candidates(for: actions[action].title, font: font)
        let offsets = Self.alternateRingLabelOffsets.map { CGVector(dx: $0.dx * unit, dy: $0.dy * unit) }
            .filter { $0 == .zero || fitsIcon(at: $0) }
        let tight = 2 * unit
        var found: AlternateRingLabel?
        search: for margin in [5 * unit, tight] {
            for offset in offsets {
                for candidate in candidates {
                    let widths = candidate.widths.map { ceil($0) + 1 }
                    guard widths.indices.allSatisfy({ fitsLine(row($0, width: widths[$0], at: offset), margin: margin) }) else { continue }
                    found = label(candidate.lines, widths: widths, at: offset)
                    break search
                }
            }
        }
        if found == nil {
            var least = CGFloat.infinity
            for offset in offsets {
                let rooms = (0..<2).map { index -> CGFloat in
                    var low: CGFloat = 0, high = key.boundingBoxOfPath.width
                    while high - low > 1 {
                        let middle = (low + high) / 2
                        if fitsLine(row(index, width: middle, at: offset), margin: tight) { low = middle } else { high = middle }
                    }
                    return low
                }
                for candidate in candidates {
                    guard zip(candidate.widths, rooms).allSatisfy({ $1 >= min($0, 2 * font.pointSize) }) || candidate.lines.count == 1
                    else { continue }
                    let lost = zip(candidate.widths, rooms).reduce(0) { $0 + max(0, $1.0 - $1.1) }
                    if lost < least { (least, found) = (lost, label(candidate.lines, widths: rooms, at: offset)) }
                }
            }
        }
        alternateRingLabelCache[cacheKey] = found
        return found
    }

    private static let alternateRingLabelOffsets: [CGVector] = {
        let steps = stride(from: CGFloat(-18), through: 18, by: 3)
        return steps.flatMap { dx in steps.map { CGVector(dx: dx, dy: $0) } }
            .filter { hypot($0.dx, $0.dy) <= 18 }
            .sorted { hypot($0.dx, $0.dy) < hypot($1.dx, $1.dy) }
    }()

    private static let alternateRingIconGap: CGFloat = 4

    private static func alternateRingIconSide(for menuLayout: RadialMenuLayout) -> CGFloat {
        max(12, (32 * unit(menuLayout)).rounded())
    }

    func menuIconImage(at index: Int) -> NSImage? {
        menuIcon(at: index).flatMap(menuIconImage(for:))
    }

    private func menuIconImage(for icon: MenuIconDrawing) -> NSImage? {
        let key = MenuIconImageKey(symbolName: icon.symbolName, side: Int(icon.rect.width.rounded()), color: icon.color,
                                   picture: icon.picture, isDark: icon.isDark, isTemplate: icon.isTemplate, opacity: icon.opacity,
                                   lucide: icon.lucide)
        if let cached = menuIconImageCache[key] { return cached }
        if let picture = icon.picture, let source = PackagePictures.image(of: picture, isDark: icon.isDark), source.size.width > 0, source.size.height > 0 {
            let live = icon.rect.width * (icon.isTemplate ? MenuIconProportion.templatePicture : MenuIconProportion.colourPicture)
            let image = Self.pictureImage(source, side: live, tint: icon.isTemplate ? icon.color : nil,
                                          opacity: icon.opacity)
            menuIconImageCache[key] = image
            return image
        }
        if let lucide = icon.lucide {
            let side = (icon.rect.width * MenuIconProportion.symbol * MenuIconProportion.lucide).rounded()
            let image = lucide.image(size: side, color: icon.color)
            menuIconImageCache[key] = image
            return image
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: icon.rect.width * MenuIconProportion.symbol, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [icon.color]))
        let image = NSImage(systemSymbolName: icon.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        menuIconImageCache[key] = image
        return image
    }

    /// Drawn from its source each time, at the destination's resolution, so a
    /// PDF stays vectors and a PNG is resampled from its own pixels.
    static func pictureImage(_ source: NSImage, side: CGFloat, tint: NSColor?, opacity: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
            let fit = min(bounds.width / source.size.width, bounds.height / source.size.height)
            let size = NSSize(width: source.size.width * fit, height: source.size.height * fit)
            let drawn = NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                               width: size.width, height: size.height)
            NSGraphicsContext.current?.imageInterpolation = .high
            if let tint {
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                context.saveGState()
                context.setAlpha(opacity)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                source.draw(in: drawn, from: .zero, operation: .sourceOver, fraction: 1)
                tint.setFill()
                drawn.fill(using: .sourceIn)
                context.endTransparencyLayer()
                context.restoreGState()
            } else {
                source.draw(in: drawn, from: .zero, operation: .sourceOver, fraction: opacity)
            }
            return true
        }
    }

    static func menuIconSide(for menuLayout: RadialMenuLayout) -> CGFloat {
        (38 * unit(menuLayout)).rounded()
    }

    func labelCentre(at index: Int) -> CGPoint {
        let angle = CGFloat.pi / 2 - slotArc(at: index).centre * 2 * .pi, lift = labelLift(at: index)
        let room = lift == 0 ? (outward: 0, up: 0) : roomForEdit(at: index)
        let radius = layout.itemCenterRadius + (9 * Self.unit(layout) + room.outward) * lift
        return CGPoint(x: bounds.midX + cos(angle) * radius, y: bounds.midY + sin(angle) * radius + room.up * lift)
    }

    private func roomForEdit(at index: Int) -> (outward: CGFloat, up: CGFloat) {
        let arc = slotArc(at: index), half = arc.width * .pi
        guard presentationMode == .editor, allowsEditing, slots[index].item != nil, half < .pi / 2 else { return (0, 0) }
        let angle = CGFloat.pi / 2 - arc.centre * 2 * .pi, margin: CGFloat = 3
        let block = titleBlock(at: index), icon = block.iconSide * 1.08, edit = Self.editButtonSize.width
        let below = block.height / 2 + editDrop(at: index), above = block.height / 2 + (icon - block.iconSide) / 2
        let rim = layout.outerRadius + raise(for: layout) - margin
        let sides = [CGVector(dx: sin(angle + half), dy: -cos(angle + half)), CGVector(dx: -sin(angle - half), dy: cos(angle - half))]
        var room: (outward: CGFloat, up: CGFloat) = (0, 0), least = CGFloat.infinity
        for outward in stride(from: 0, through: 32 * Self.unit(layout), by: 2) {
            let radius = layout.itemCenterRadius + 9 * Self.unit(layout) + outward
            let x = cos(angle) * radius, foot = sin(angle) * radius - below, head = sin(angle) * radius + above
            var needed: CGFloat = 0, free = sqrt(max(0, rim * rim - pow(abs(x) + icon / 2, 2))) - head
            for inward in sides {
                if inward.dy > 0.01 {
                    let inside = x * inward.dx - edit / 2 * abs(inward.dx) + foot * inward.dy
                    needed = max(needed, (margin - inside) / inward.dy)
                } else if inward.dy < -0.01 {
                    let inside = x * inward.dx - icon / 2 * abs(inward.dx) + head * inward.dy
                    free = min(free, (inside - margin) / -inward.dy)
                }
            }
            let up = min(needed, max(free, 0)), missing = needed - up + max(-free, 0)
            if missing < least { (room, least) = ((outward, up), missing) }
            if missing == 0 { break }
        }
        return room
    }

    private static let editButtonSize = CGSize(width: 44, height: 20)

    private func editDrop(at index: Int) -> CGFloat {
        (appOverrideTag(for: slots[index]) == nil ? 0 : Self.tagHeight(layout)) + 6 + Self.editButtonSize.height
    }

    private func titleBlock(at index: Int) -> (title: MenuTitleLayout, titleHeight: CGFloat, iconSide: CGFloat, height: CGFloat) {
        let font = menuTitleFont(size: Self.menuTitleFontSize(for: layout) * appearanceConfiguration.fontScale)
        let title = MenuTitleLayout(lines: titleLines(slots[index].title, maxWidth: Self.menuTitleWidth(for: layout), font: font),
                                    font: font, lineHeight: ceil(font.ascender - font.descender + font.leading))
        let titleHeight = appearanceConfiguration.showsMenuItemNames ? title.height : 0
        let iconSide = slots[index].item == nil ? 0 : Self.menuIconSide(for: layout)
        let gap = iconSide > 0 && titleHeight > 0 ? 5 * Self.unit(layout) : 0
        return (title, titleHeight, iconSide, titleHeight + iconSide + gap)
    }

    private func labelLift(at index: Int) -> CGFloat {
        slotDragPlaceholderIndex == index ? 0 : raiseValue(at: index)
    }

    func iconGrowth(at index: Int) -> CGFloat { 1 + 0.08 * labelLift(at: index) }

    private func titleDrawingMetrics(at index: Int) -> MenuTitleDrawingMetrics {
        let point = labelCentre(at: index), titleWidth = Self.menuTitleWidth(for: layout)
        let (title, titleHeight, iconSide, blockHeight) = titleBlock(at: index)
        let baseTitleRect = NSRect(x: point.x - titleWidth / 2, y: point.y - blockHeight / 2,
                                   width: titleWidth, height: blockHeight)
        var titleRect = baseTitleRect
        var editButtonRect = NSRect.zero
        if presentationMode == .editor, allowsEditing, slots[index].item != nil, index == selectedIndex {
            let size = Self.editButtonSize
            editButtonRect = NSRect(x: (point.x - size.width / 2).rounded(), y: (baseTitleRect.minY - editDrop(at: index)).rounded(),
                                    width: size.width, height: size.height)
        }
        let grownSide = iconSide * iconGrowth(at: index)
        let iconRect = iconSide > 0
            ? NSRect(x: titleRect.midX - grownSide / 2, y: titleRect.maxY - iconSide / 2 - grownSide / 2,
                     width: grownSide, height: grownSide)
            : nil
        titleRect.size.height = max(titleHeight, 1)
        return MenuTitleDrawingMetrics(point: point, layout: title, rect: titleRect,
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

    static func menuTitleFontSize(for menuLayout: RadialMenuLayout) -> CGFloat {
        max(9, 13 * unit(menuLayout))
    }

    static func menuTitleWidth(for menuLayout: RadialMenuLayout) -> CGFloat {
        let halfSectorAngle = min(.pi / CGFloat(menuLayout.itemCount), .pi / 2)
        let radius = max(menuLayout.itemCenterRadius - 22 * unit(menuLayout), 1)
        return max(36, 0.8 * 2 * radius * sin(halfSectorAngle))
    }

    static func fitsTwoLines(of font: NSFont, in menuLayout: RadialMenuLayout) -> Bool {
        let count = CGFloat(menuLayout.itemCount), half = .pi / count
        guard half < .pi / 2 else { return true }
        let height = 2 * ceil(font.ascender - font.descender + font.leading) + menuIconSide(for: menuLayout) + 5 * unit(menuLayout)
        let width = menuTitleWidth(for: menuLayout)
        return (0..<menuLayout.itemCount).allSatisfy { index in
            let angle = CGFloat.pi / 2 - CGFloat(index) / count * 2 * .pi
            let foot = sin(angle) * menuLayout.itemCenterRadius - height / 2
            return [-width / 2, width / 2].allSatisfy { side in
                let x = cos(angle) * menuLayout.itemCenterRadius + side
                return x * sin(angle + half) - foot * cos(angle + half) >= 0 && foot * cos(angle - half) - x * sin(angle - half) >= 0
            }
        }
    }

    private func titleLines(_ title: String, maxWidth: CGFloat, font: NSFont) -> [String] {
        let key = MenuTitleLayoutCacheKey(title: title, width: maxWidth, font: font)
        if let lines = menuTitleLinesCache[key] { return lines }
        // Every step of the Menu Size slider is a width of its own.
        if menuTitleLinesCache.count > 256 { menuTitleLinesCache.removeAll(keepingCapacity: true) }
        let lines = MenuTitleLayoutEngine.lines(of: title, maxWidth: Self.fitsTwoLines(of: font, in: layout) ? maxWidth : .infinity, font: font)
        menuTitleLinesCache[key] = lines
        return lines
    }
}

extension RadialMenuView: NSDraggingSource {
    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .move
    }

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

    func slotDragMoved(toScreen screenPoint: NSPoint) {
        guard draggedSlotID != nil else { return }
        MenuDragGhost.current?.move(toScreen: screenPoint)
        let armed = isOffMenu(screenPoint) && (dragOriginalSlots?.count ?? 0) > 1
        if armed != dragRemovalArmed {
            dragRemovalArmed = armed
            if armed { previewSlotRemoval() } else { restoreAfterRemovalPreview() }
            onSlotDragPhase?(armed ? .removing : .moving)
        }
        updateSlotDragGhost()
    }

    func slotDragEnded(atScreen screenPoint: NSPoint, operation: NSDragOperation) {
        defer {
            editorMouseDownIndex = nil
            editorMouseDownIsEdit = false
            editorDragStarted = false
            onSlotDragPhase?(nil)
        }
        guard operation.isEmpty, let id = draggedSlotID, let original = dragOriginalSlots,
              let index = original.firstIndex(where: { $0.id == id }) else { return }
        if dragRemovalArmed || isOffMenu(screenPoint), original.count > 1 {
            MenuDragGhost.current?.land(atScreen: nil)
            if !dragRemovalArmed { previewSlotRemoval() }
            if onEditorSlotRemove?(index) == true { return }
            cancelSlotMovePreview()
            return
        }
        cancelSlotMovePreview()
        MenuDragGhost.current?.cancel(toScreen: iconScreenPoint(at: index))
    }
}
