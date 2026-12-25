import AppKit
import Carbon
import SpinnetCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

/// The radial Menu as the Menu Editor presents it: selecting a Slot without
/// running its Action, drag previews that displace Slots before anything is
/// committed, the edit affordances on a Slot, and how a Slot titles itself.
final class EditorModeMenuTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    @MainActor
    func testEditorMenuSurfaceIsVisiblyDistinctFromSettingsBackground() throws {
        // An off-screen render draws no Core Animation filters, which the
        // flowing stage's glass saturates with; the still stage is drawn
        // whole and is what the eye compares against.
        FlowingStageLayerView.isFrozen = true
        defer { FlowingStageLayerView.isFrozen = false }
        let controller = try makeController()
        guard let contentView = controller.window?.contentView else {
            return XCTFail("Settings window has no content view")
        }

        controller.window?.appearance = NSAppearance(named: .aqua)
        // The Menu Theme is saved where other suites change it: pin Light,
        // the case this check is about, so the result does not depend on
        // which suite ran before.
        controller.model.appearance.theme = MenuAppearanceConfiguration.Theme.light.rawValue
        contentView.layoutSubtreeIfNeeded()
        let image = try render(contentView)

        // Both probes are placed from the Menu's own frame. Fixed coordinates
        // drift as the page is laid out again, and they did: the pair this test
        // used to carry had ended up on two shades of the same page background.
        //
        // colorAt also takes pixels while the frame is in view coordinates, so
        // a Retina backing needs the scale applied or every probe lands at half
        // the intended point.
        let menu = try XCTUnwrap(findRadialMenu(in: contentView), "No Editor Mode Menu in the window")
        let menuFrame = menu.convert(menu.bounds, to: contentView)
        let scale = CGFloat(image.pixelsWide) / contentView.bounds.width
        func sample(x: CGFloat, y: CGFloat) throws -> NSColor {
            try XCTUnwrap(image.colorAt(x: Int(x * scale), y: Int(y * scale)),
                          "No pixel at view point (\(x), \(y))")
        }

        // The keys are glass over the stage, so a key is compared with the
        // stage right beside it, below the Menu where nothing else is drawn:
        // a key three quarters of the way out, and the stage 40 points past
        // the rim on the same line. (A far corner of the canvas is a
        // different, lighter part of the stage and says nothing.)
        let outer = menu.geometryLayout.outerRadius
        func probe(_ distance: CGFloat) throws -> NSColor {
            let point = menu.convert(NSPoint(x: menu.bounds.midX, y: menu.bounds.midY - distance), to: contentView)
            return try sample(x: point.x, y: point.y)
        }
        let menuSurface = try probe(outer * 0.75)
        let background = try probe(outer + 40)

        // The veil over the key lifts it well clear of the stage it shows; a
        // Menu that vanished into the stage would be near 0.
        XCTAssertGreaterThan(
            colorDistance(background, menuSurface),
            0.05,
            "The Editor Mode Menu should remain clearly visible against the Settings background"
        )
    }

    /// The Editor Mode Menu is larger than the base geometry, and on a fixed
    /// canvas a larger Menu Size still draws a larger Menu that fits it.
    func testVirtualMenuPreviewUsesALargerScaleThatFitsItsCanvas() throws {
        let view = RadialMenuView(
            items: [],
            mode: .editor,
            allowsEditing: false,
            previewScale: 1.16
        )
        view.applyAppearance(MenuAppearanceConfiguration(menuSize: "Medium"))
        XCTAssertGreaterThan(view.geometryLayout.outerRadius, 142)

        let largePreview = RadialMenuView(
            slots: [],
            mode: .editor,
            allowsEditing: false,
            previewScale: 1.16,
            previewCanvasDiameter: 376
        )
        largePreview.applyAppearance(MenuAppearanceConfiguration(menuSize: "200"))
        let largeOuterRadius = largePreview.geometryLayout.outerRadius
        XCTAssertEqual(largePreview.bounds.width, 376, accuracy: 0.1)
        XCTAssertLessThanOrEqual(largePreview.geometryLayout.contentDiameter, 376)

        largePreview.applyAppearance(MenuAppearanceConfiguration(menuSize: "Medium"))
        XCTAssertLessThan(largePreview.geometryLayout.outerRadius, largeOuterRadius)
    }

    func testAppearanceOnlyMenuUpdateDoesNotReloadEditorModeMenuSlots() throws {
        let actionID = ActionID("appearance-update-action")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: actionID),
            primaryAction: MenuActionPresentation(
                actionID: actionID,
                title: "Open URL",
                availability: .available
            ),
            alternateActions: []
        )
        let slots = [MenuSlotPresentation.occupied(item)]
        let view = RadialMenuView(slots: slots, mode: .editor)
        view.selectEditorItem(at: 0)

        view.update(
            slots: slots,
            appearance: MenuAppearanceConfiguration(menuSize: "Large")
        )

        XCTAssertEqual(
            view.selectedIndex,
            0,
            "Changing Menu Appearance should not reload unchanged Menu Slots"
        )
    }

    func testEditorMenuSelectsSlotsWithoutExecutingActions() throws {
        let actionID = ActionID("editor-action")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: actionID),
            primaryAction: MenuActionPresentation(
                actionID: actionID,
                title: "Open URL",
                availability: .available
            ),
            alternateActions: []
        )
        let view = RadialMenuView(items: [item], mode: .editor)
        let window = HostWindow(
            contentRect: view.bounds,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        var selectedIndex: Int?
        var editedIndex: Int?
        var primaryExecutionCount = 0
        var alternateExecutionCount = 0
        view.onEditorSelection = { selectedIndex = $0 }
        view.onEditorEditRequested = { editedIndex = $0 }
        view.onPrimarySelection = { _ in primaryExecutionCount += 1 }
        view.onAlternateSelection = { _ in alternateExecutionCount += 1 }

        let location = NSPoint(x: view.bounds.midX, y: view.bounds.midY + 90)
        let hover = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved,
            location: location,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        ))
        view.mouseMoved(with: hover)
        // As in Runtime Mode, the Slot under the pointer is the selected one
        // (Zeke's review of #145); selecting runs nothing.
        XCTAssertEqual(selectedIndex, 0, "Hovering a Slot selects it")
        XCTAssertEqual(view.selectedIndex, 0, "Hovering a Slot selects it")
        XCTAssertEqual(primaryExecutionCount, 0, "Selecting a Slot must not run its Action")
        selectedIndex = nil

        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type,
                location: location,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            ))
            if type == .leftMouseDown {
                view.mouseDown(with: event)
            } else {
                view.mouseUp(with: event)
            }
        }

        XCTAssertEqual(selectedIndex, 0, "Clicking a Slot should focus it")
        XCTAssertNil(editedIndex, "Clicking the Slot body must not open editing")

        let editButton = try XCTUnwrap(view.subviews.compactMap { $0 as? NSButton }.first)
        XCTAssertEqual(editButton.title, "Edit")
        XCTAssertEqual(editButton.accessibilityLabel(), "Edit Menu Item in Slot 1")

        let editLocation = NSPoint(
            x: view.editorEditButtonRect(at: 0).midX,
            y: view.editorEditButtonRect(at: 0).midY
        )
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type,
                location: editLocation,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            ))
            if type == .leftMouseDown {
                view.mouseDown(with: event)
            } else {
                view.mouseUp(with: event)
            }
        }

        XCTAssertEqual(editedIndex, 0, "Only the in-slot Edit button should open editing")
        XCTAssertEqual(primaryExecutionCount, 0)
        XCTAssertEqual(alternateExecutionCount, 0)
    }

    func testVirtualMenuPreviewKeepsSelectionWithItsSlotGeometry() throws {
        let view = RadialMenuView(
            slots: Array(repeating: .empty, count: 8),
            mode: .editor,
            allowsEditing: true,
            previewScale: 1.16,
            previewCanvasDiameter: 376
        )
        view.applyAppearance(MenuAppearanceConfiguration(theme: "Dark"))
        view.selectEditorItem(at: 3)
        let window = HostWindow(
            contentRect: view.bounds,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        let image = try render(view)
        let scale = CGFloat(image.pixelsWide) / view.bounds.width
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let radius = view.geometryLayout.outerRadius - 24

        // The selected Slot rises onto the brighter raised glass.
        func accentRed(at index: Int, invertY: Bool) throws -> CGFloat {
            let itemCenter = view.geometryLayout.itemCenter(index: index, center: center)
            let distance = hypot(itemCenter.x - center.x, itemCenter.y - center.y)
            let point = CGPoint(
                x: center.x + (itemCenter.x - center.x) * radius / distance,
                y: center.y + (itemCenter.y - center.y) * radius / distance
            )
            let color = try XCTUnwrap(image.colorAt(
                x: Int((point.x * scale).rounded()),
                y: Int(((invertY ? view.bounds.height - point.y : point.y) * scale).rounded())
            )).usingColorSpace(.deviceRGB)
            return try XCTUnwrap(color).brightnessComponent
        }

        XCTAssertGreaterThan(
            try accentRed(at: 3, invertY: true),
            try accentRed(at: 0, invertY: true) + 0.05,
            "The selected Slot's highlight must stay with its label and wedge"
        )
    }

    func testEditorMenuKeepsWrappedTitleAboveItsEditButtonInEverySlot() throws {
        let title = "Copy Selected Text"
        let actionID = ActionID("wrapped-title-layout")
        let configuration = try MenuItemConfiguration(
            primaryActionID: actionID,
            alias: title
        )
        let item = MenuItemPresentation(
            configuration: configuration,
            primaryAction: MenuActionPresentation(
                actionID: actionID,
                title: title,
                availability: .available
            ),
            alternateActions: []
        )
        let slots = Array(repeating: MenuSlotPresentation.occupied(item), count: 9)
        let view = RadialMenuView(slots: slots, mode: .editor)

        // Only the selected Slot carries Edit, under its title, as on the
        // Menu Editor board; the others keep their title where it always is.
        for index in slots.indices {
            view.selectEditorItem(at: index)
            let slotTitleRect = view.menuTitleRect(at: index)
            let button = view.editorEditButtonRect(at: index)
            XCTAssertFalse(button.isEmpty, "The selected Slot \(index) shows Edit")
            XCTAssertLessThanOrEqual(button.maxY, slotTitleRect.minY - 4,
                                     "A wrapped title must not overlap its Edit control")
            XCTAssertTrue(view.editorEditButtonRect(at: (index + 1) % slots.count).isEmpty,
                          "A Slot that is not selected shows no Edit")
        }
    }

    func testSlotDragPreviewMovesEmptyAndOccupiedSlotsWithoutCommitting() throws {
        let names: [String?] = [nil, nil, "Bob", nil, "BiliBili", nil, "Paste", "Copy Selected Text", "Cut"]
        let slots = try names.enumerated().map { index, title -> EditorMenuSlot in
            guard let title else {
                return EditorMenuSlot(id: UUID(), presentation: .empty)
            }
            let actionID = ActionID("preview-" + String(index))
            let item = MenuItemPresentation(
                configuration: try MenuItemConfiguration(primaryActionID: actionID, alias: title),
                primaryAction: MenuActionPresentation(actionID: actionID, title: title, availability: .available),
                alternateActions: []
            )
            return EditorMenuSlot(id: UUID(), presentation: .occupied(item))
        }
        let view = RadialMenuView(
            slots: slots.map(\.presentation), mode: .editor,
            previewScale: 1.24, previewCanvasDiameter: 432
        )
        let appearance = MenuAppearanceConfiguration(theme: "Dark", menuSize: "150", font: "SF Mono")
        view.updateEditorSlots(slots, appearance: appearance)
        let window = HostWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        var committed = false
        view.onSlotDrop = { _, _ in committed = true; return true }

        func capture(_ filename: String) throws {
            guard let directory = ProcessInfo.processInfo.environment["SPINNET_UI_ARTIFACT_DIR"] else { return }
            let url = URL(fileURLWithPath: directory, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let bitmap = try render(view)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: url.appendingPathComponent(filename))
        }
        try capture("slots-before.png")
        let buttonIdentities = view.subviews.compactMap { $0 as? NSButton }.map(ObjectIdentifier.init)
        XCTAssertTrue(view.previewSlotMove(id: slots[7].id, to: 2))
        XCTAssertEqual(view.subviews.compactMap { $0 as? NSButton }.map(ObjectIdentifier.init), buttonIdentities)
        XCTAssertEqual(view.editorSlots[2], slots[7])
        XCTAssertEqual(view.editorSlots[1], slots[2])
        XCTAssertFalse(committed)
        XCTAssertEqual(view.slotDragPlaceholderIndex, 2)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            XCTAssertEqual(view.displayedSlotPosition(at: 1), 2, accuracy: 0.01)
            // The first frame draws the Menu's bitmap first; sample until the
            // Slot is on its way, and it must pass between its two places.
            var midway = false
            let deadline = Date().addingTimeInterval(0.15)
            while !midway, Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                let position = view.displayedSlotPosition(at: 1)
                midway = position > 1 && position < 2
            }
            XCTAssertTrue(midway, "The Slot moves over, not jumps")
            try capture("slots-mid-displacement.png")
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.22))
        XCTAssertEqual(view.displayedSlotPosition(at: 1), 1, accuracy: 0.01)
        try capture("slots-during-drag.png")
        view.cancelSlotMovePreview()
        XCTAssertEqual(view.editorSlots, slots)
        XCTAssertTrue(view.previewSlotMove(id: slots[0].id, to: 4))
        XCTAssertEqual(view.editorSlots[4], slots[0])
        XCTAssertTrue(view.editorSlots[4].presentation.isEmpty)
        view.cancelSlotMovePreview()
        XCTAssertEqual(view.editorSlots, slots)
        XCTAssertFalse(view.previewSlotMove(id: UUID(), to: 0))
        XCTAssertFalse(view.previewSlotMove(id: slots[0].id, to: 99))
        XCTAssertTrue(view.previewSlotMove(id: slots[7].id, to: 2))
        view.updateEditorSlots(slots, appearance: appearance)
        view.selectEditorItem(at: 7)
        XCTAssertEqual(view.editorSlots[2], slots[7], "An unchanged model refresh must preserve the preview")
        XCTAssertEqual(view.selectedIndex, 2, "A model selection refresh must keep highlighting the dragged Slot")
        let refreshed = Array(slots.reversed())
        view.updateEditorSlots(refreshed, appearance: appearance)
        view.cancelSlotMovePreview()
        XCTAssertEqual(view.editorSlots, refreshed, "Cancellation must not restore stale authoritative state")
        XCTAssertFalse(committed)
    }

    /// A Library Preset over a Slot's middle replaces it, or fills it when
    /// empty; over the fifth at either side it opens a new Slot there, which
    /// shows while the Preset is over it and closes when it leaves. The Hub
    /// fills the first Empty Slot.
    func testALibraryPresetTargetsAsTheDragDesignZonesTheRing() throws {
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: ActionID("kept")),
            primaryAction: MenuActionPresentation(actionID: ActionID("kept"), title: "Kept", availability: .available),
            alternateActions: []
        )
        let slots = [EditorMenuSlot(id: UUID(), presentation: .occupied(item)),
                     EditorMenuSlot(id: UUID(), presentation: .occupied(item)),
                     EditorMenuSlot(id: UUID(), presentation: .empty)]
        let view = RadialMenuView(slots: slots.map(\.presentation), mode: .editor)
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        let window = HostWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        let pasteboard = NSPasteboard(name: .init(UUID().uuidString))
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("com.example.preset", forType: RadialMenuView.libraryPresetPasteboardType)
        // Degrees clockwise from 12 o'clock; Slot 0 is centred there and
        // each Slot spans 120 degrees.
        func point(_ degrees: CGFloat, radius: CGFloat? = nil) -> NSPoint {
            let radians = degrees * .pi / 180
            let radius = radius ?? view.geometryLayout.itemCenterRadius
            return view.convert(NSPoint(x: view.bounds.midX + sin(radians) * radius,
                                        y: view.bounds.midY + cos(radians) * radius), to: nil)
        }
        var inserted: [Int] = []
        var placed: [Int] = []
        view.onPresetInsert = { XCTAssertEqual($0, "com.example.preset"); inserted.append($1); return true }
        view.onPresetDrop = { _, index in placed.append(index); return true }

        let cases: [(CGFloat, RadialMenuView.PresetDropTarget)] = [
            (50, .insert(1)), (-50, .insert(0)), (170, .insert(2)), (0, .replace(0)), (120, .replace(1)), (240, .fill(2))
        ]
        for (degrees, expected) in cases {
            let sender = SlotDraggingInfo(source: view, pasteboard: pasteboard, location: point(degrees))
            XCTAssertEqual(view.draggingEntered(sender), .copy, "\(degrees)°")
            XCTAssertEqual(view.presetDropTarget, expected, "\(degrees)°")
            if case .insert(let index) = expected {
                XCTAssertEqual(view.editorSlots.count, 4, "A new Slot opens for the Preset")
                XCTAssertEqual(view.presetIncomingIndex, index)
                XCTAssertEqual(view.draggingUpdated(sender), .copy)
                XCTAssertEqual(view.presetDropTarget, expected, "Over the opened Slot the Preset keeps its place")
            } else {
                XCTAssertEqual(view.editorSlots.count, 3)
            }
            XCTAssertTrue(view.performDragOperation(sender))
        }
        XCTAssertEqual(inserted, [1, 0, 2])
        XCTAssertEqual(placed, [0, 1, 2])

        // Over the Hub: the first Empty Slot.
        let hub = SlotDraggingInfo(source: view, pasteboard: pasteboard, location: point(0, radius: 0))
        XCTAssertEqual(view.draggingEntered(hub), .copy)
        XCTAssertEqual(view.presetDropTarget, .fill(2))
        XCTAssertEqual(view.editorSlots.map(\.id), slots.map(\.id), "A stale opened Slot closes for the next drag")

        // An opened Slot closes again when the Preset leaves the Menu.
        let side = SlotDraggingInfo(source: view, pasteboard: pasteboard, location: point(50))
        XCTAssertEqual(view.draggingUpdated(side), .copy)
        XCTAssertEqual(view.editorSlots.count, 4)
        side.draggingLocation = NSPoint(x: -100, y: -100)
        view.draggingExited(side)
        XCTAssertNil(view.presetDropTarget)
        XCTAssertEqual(view.editorSlots.map(\.id), slots.map(\.id))
    }

    /// Add to Menu shows where the Plugin goes before it does: the first
    /// Empty Slot, else a new one after the last, and nothing in a full Menu.
    func testThePointerOnAddToMenuShowsWhereItGoes() throws {
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: ActionID("kept")),
            primaryAction: MenuActionPresentation(actionID: ActionID("kept"), title: "Kept", availability: .available),
            alternateActions: []
        )
        func menu(_ slots: [MenuSlotPresentation]) -> RadialMenuView {
            let view = RadialMenuView(slots: slots, mode: .editor)
            view.updateEditorSlots(slots.map { EditorMenuSlot(id: UUID(), presentation: $0) }, appearance: MenuAppearanceConfiguration())
            view.presetPreview = { _ in ("Smart Jump", .neutral) }
            return view
        }
        let view = menu([.occupied(item), .empty, .empty]), slots = view.editorSlots
        view.selectEditorItem(at: 0)
        XCTAssertEqual(view.raiseTarget(at: 0), 1)
        view.previewPlacement(of: "com.example.preset")
        XCTAssertEqual(view.raiseTarget(at: 0), 0, "The selected Slot rests, so the words above the Menu are not about it")
        let words = view.hintRect(size: NSSize(width: 160, height: 28), at: 1, using: view.layout, in: view.bounds)
        XCTAssertGreaterThan(words.midY, view.bounds.midY, "They stand above the Menu, wherever the Slot is")
        XCTAssertEqual(view.presetDropTarget, .fill(1))
        XCTAssertEqual(view.hintSlot, 1)
        XCTAssertEqual(view.labelOpacity(at: 1), 0.55, accuracy: 0.001)
        XCTAssertEqual(view.labelOpacity(at: 0), 1)
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        XCTAssertEqual(view.presetDropTarget, .fill(1), "A refresh that changes nothing keeps it")
        view.previewPlacement(of: nil)
        XCTAssertNil(view.presetDropTarget)
        XCTAssertEqual(view.raiseTarget(at: 0), 1)
        XCTAssertEqual(view.editorSlots, slots)

        let occupied = menu([.occupied(item), .occupied(item)])
        occupied.previewPlacement(of: "com.example.preset")
        XCTAssertEqual(occupied.presetDropTarget, .insert(2))
        XCTAssertEqual(occupied.editorSlots.count, 3)
        occupied.previewPlacement(of: nil)
        XCTAssertEqual(occupied.editorSlots.count, 2)

        let full = menu(Array(repeating: .occupied(item), count: 12))
        full.previewPlacement(of: "com.example.preset")
        XCTAssertNil(full.presetDropTarget)
        XCTAssertEqual(full.editorSlots.count, 12)
    }

    /// Dragged off the Menu, a Slot's ring closes over it and letting go
    /// removes it at once; back on the Menu its gap opens again.
    func testASlotDraggedOffTheMenuIsRemovedAtOnce() throws {
        let slots = (0..<4).map { _ in EditorMenuSlot(id: UUID(), presentation: .empty) }
        let view = RadialMenuView(slots: slots.map(\.presentation), mode: .editor)
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        let window = HostWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        var removed: [Int] = []
        var phases: [RadialMenuView.SlotDragPhase?] = []
        view.onEditorSlotRemove = { removed.append($0); return true }
        view.onSlotDragPhase = { phases.append($0) }
        func screen(_ point: NSPoint) -> NSPoint { window.convertPoint(toScreen: view.convert(point, to: nil)) }
        let off = screen(NSPoint(x: view.bounds.midX, y: view.bounds.midY - view.geometryLayout.outerRadius - 40))
        let title = view.menuTitleRect(at: 1)
        let on = screen(NSPoint(x: title.midX, y: title.midY))

        XCTAssertTrue(view.previewSlotMove(id: slots[1].id, to: 1))
        view.slotDragMoved(toScreen: off)
        XCTAssertTrue(view.dragRemovalArmed)
        XCTAssertEqual(view.editorSlots.map(\.id), [0, 2, 3].map { slots[$0].id }, "The ring closes over the Slot")
        XCTAssertNil(view.slotDragPlaceholderIndex)
        XCTAssertEqual(phases.last, .some(.removing))

        view.slotDragMoved(toScreen: on)
        XCTAssertFalse(view.dragRemovalArmed)
        XCTAssertEqual(view.editorSlots.map(\.id), slots.map(\.id), "Back on the Menu, its gap opens again")
        XCTAssertEqual(view.slotDragPlaceholderIndex, 1)

        view.slotDragMoved(toScreen: off)
        view.slotDragEnded(atScreen: off, operation: [])
        XCTAssertEqual(removed, [1], "Letting go off the Menu removes the Slot without asking")
        XCTAssertEqual(phases.last, .some(nil))
        let remaining = [0, 2, 3].map { slots[$0] }
        XCTAssertEqual(view.editorSlots, remaining, "The closed ring stays while the Menu comes back")
        view.updateEditorSlots(remaining, appearance: MenuAppearanceConfiguration())
        XCTAssertFalse(view.dragRemovalArmed)
        XCTAssertEqual(view.editorSlots, remaining)
    }

    /// Carried right out of the Menu's canvas, as to the Remove well at the
    /// stage's foot, the Slot still goes on letting go: AppKit telling the
    /// Menu, as a drop target, that the drag left it must not drop the drag.
    /// Over an Edit control on the way out, the same.
    func testASlotCarriedOutOfTheCanvasIsStillRemovedOnLettingGo() throws {
        let slots = (0..<4).map { _ in EditorMenuSlot(id: UUID(), presentation: .empty) }
        let view = RadialMenuView(slots: slots.map(\.presentation), mode: .editor)
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        let window = HostWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        var removed: [Int] = []
        view.onEditorSlotRemove = { removed.append($0); return true }
        let pasteboard = NSPasteboard(name: .init(UUID().uuidString))
        pasteboard.clearContents()
        pasteboard.setString(slots[1].id.uuidString, forType: RadialMenuView.slotPasteboardType)
        // Below the canvas, where the Remove well sits.
        let outside = NSPoint(x: view.bounds.midX, y: -60)
        let onScreen = window.convertPoint(toScreen: view.convert(outside, to: nil))

        XCTAssertTrue(view.previewSlotMove(id: slots[1].id, to: 1))
        view.slotDragMoved(toScreen: onScreen)
        XCTAssertTrue(view.dragRemovalArmed)
        view.draggingExited(SlotDraggingInfo(source: view, pasteboard: pasteboard, location: view.convert(outside, to: nil)))
        XCTAssertTrue(view.dragRemovalArmed, "Leaving the canvas keeps the drag")
        XCTAssertEqual(view.editorSlots.map(\.id), [0, 2, 3].map { slots[$0].id }, "The ring stays closed over the Slot")
        view.slotDragMoved(toScreen: onScreen)
        view.slotDragEnded(atScreen: onScreen, operation: [])
        XCTAssertEqual(removed, [1], "Letting go out there removes the Slot")
    }

    /// The last Slot cannot go: off the Menu nothing closes, and letting go
    /// takes it back.
    func testTheLastSlotIsNotRemovedByDraggingItOff() throws {
        let slots = [EditorMenuSlot(id: UUID(), presentation: .empty)]
        let view = RadialMenuView(slots: slots.map(\.presentation), mode: .editor)
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        let window = HostWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        var removed: [Int] = []
        view.onEditorSlotRemove = { removed.append($0); return true }
        let off = window.convertPoint(toScreen: view.convert(
            NSPoint(x: view.bounds.midX, y: view.bounds.midY - view.geometryLayout.outerRadius - 40), to: nil))
        XCTAssertTrue(view.previewSlotMove(id: slots[0].id, to: 0))
        view.slotDragMoved(toScreen: off)
        XCTAssertFalse(view.dragRemovalArmed)
        view.slotDragEnded(atScreen: off, operation: [])
        XCTAssertTrue(removed.isEmpty)
        XCTAssertEqual(view.editorSlots, slots)
    }

    func testNativeSlotDragDisplacesEmptySlotAndReservesGapWithoutReplacement() throws {
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: ActionID("drag"), alias: "Moving"),
            primaryAction: MenuActionPresentation(actionID: ActionID("drag"), title: "Moving", availability: .available),
            alternateActions: []
        )
        let slots = [EditorMenuSlot(id: UUID(), presentation: .occupied(item)),
                     EditorMenuSlot(id: UUID(), presentation: .empty),
                     EditorMenuSlot(id: UUID(), presentation: .empty)]
        let view = RadialMenuView(slots: slots.map(\.presentation), mode: .editor)
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        let window = HostWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        let pasteboard = NSPasteboard(name: .init(UUID().uuidString))
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString(slots[0].id.uuidString, forType: RadialMenuView.slotPasteboardType)
        let targetRect = view.menuTitleRect(at: 1)
        let sender = SlotDraggingInfo(source: view, pasteboard: pasteboard,
                                      location: view.convert(NSPoint(x: targetRect.midX, y: targetRect.midY), to: nil))
        var committedTarget: Int?
        var replacementRequested = false
        view.onSlotDrop = { order, id in
            XCTAssertEqual(id, slots[0].id)
            XCTAssertEqual(order, [slots[1].id, slots[0].id, slots[2].id])
            committedTarget = order.firstIndex(of: id)
            return true
        }
        view.onPresetDrop = { _, _ in replacementRequested = true; return true }
        XCTAssertEqual(view.draggingEntered(sender), .move)
        XCTAssertEqual(view.editorSlots.map(\.id), [slots[1].id, slots[0].id, slots[2].id])
        XCTAssertNil(committedTarget)
        XCTAssertFalse(view.subviews.compactMap { $0 as? NSButton }.contains { $0.tag == 1 && !$0.isHidden },
                       "The lifted Slot must leave a gap, not another rendered item under the drag image")
        // Extra text representations must never turn an internal move into a Library copy.
        pasteboard.setString("not-a-library-preset", forType: .string)
        XCTAssertEqual(view.draggingUpdated(sender), .move)
        for _ in 0..<5 {
            XCTAssertEqual(view.draggingUpdated(sender), .move)
            XCTAssertEqual(view.editorSlots.map(\.id), [slots[1].id, slots[0].id, slots[2].id])
        }
        XCTAssertTrue(view.performDragOperation(sender))
        XCTAssertEqual(committedTarget, 1)
        XCTAssertFalse(replacementRequested)
        XCTAssertEqual(view.editorSlots.map(\.id), [slots[1].id, slots[0].id, slots[2].id],
                       "An accepted drop keeps its order while the Menu comes back from the model")
        XCTAssertNil(view.slotDragPlaceholderIndex)
        // The model here commits nothing: it hands the Menu back as it was.
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())

        pasteboard.clearContents()
        pasteboard.setString(slots[1].id.uuidString, forType: RadialMenuView.slotPasteboardType)
        let firstRect = view.menuTitleRect(at: 0)
        sender.draggingLocation = view.convert(NSPoint(x: firstRect.midX, y: firstRect.midY), to: nil)
        XCTAssertEqual(view.draggingEntered(sender), .move)
        XCTAssertEqual(view.editorSlots.map(\.id), [slots[1].id, slots[0].id, slots[2].id],
                       "Dragging an Empty Slot must displace the occupied Slot too")
        view.draggingExited(sender)
        XCTAssertEqual(view.slotDragPlaceholderIndex, 0, "Crossing a child view must not cancel the drag")
        sender.draggingLocation = NSPoint(x: -100, y: -100)
        view.draggingExited(sender)
        XCTAssertEqual(view.slotDragPlaceholderIndex, 0, "Leaving the canvas keeps the drag: its source decides at the end")
        // Let go on the Menu with no drop taken: everything goes back.
        view.slotDragEnded(atScreen: window.convertPoint(toScreen: view.convert(NSPoint(x: firstRect.midX, y: firstRect.midY), to: nil)),
                           operation: [])
        XCTAssertNil(view.slotDragPlaceholderIndex)
        XCTAssertEqual(view.editorSlots, slots)
    }

    func testCircularDragLocksOppositeDirectionBuffersBoundaryAndCommitsPreview() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        for _ in 0..<7 { model.menuEditor.addEmptySlot() }
        let original = model.menuEditor.editorSlots
        let configuration = model.editor.configuration
        let view = RadialMenuView(slots: original.map(\.presentation), mode: .editor)
        view.updateEditorSlots(original, appearance: MenuAppearanceConfiguration())
        let window = HostWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        let board = NSPasteboard(name: .init(UUID().uuidString))
        defer { board.releaseGlobally() }
        board.setString(original[0].id.uuidString, forType: RadialMenuView.slotPasteboardType)
        // Slot k is centred on position k, and position 0 is 12 o'clock.
        func point(_ position: CGFloat) -> NSPoint {
            let angle = CGFloat.pi / 2 - position * 2 * .pi / 8
            let radius = view.bounds.width * 0.38
            return view.convert(NSPoint(x: view.bounds.midX + cos(angle) * radius,
                                        y: view.bounds.midY + sin(angle) * radius), to: nil)
        }
        let sender = SlotDraggingInfo(source: view, pasteboard: board, location: point(0))
        XCTAssertEqual(view.draggingEntered(sender), .move)
        sender.draggingLocation = point(7)
        XCTAssertEqual(view.draggingUpdated(sender), .move)
        XCTAssertEqual(view.editorSlots.map(\.id), [7, 1, 2, 3, 4, 5, 6, 0].map { original[$0].id })
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            XCTAssertEqual(view.displayedSlotPosition(at: 0), -1, accuracy: 0.01)
        }
        sender.draggingLocation = point(4)
        XCTAssertEqual(view.draggingUpdated(sender), .move)
        let oppositeOrder = [7, 1, 2, 3, 0, 4, 5, 6].map { original[$0].id }
        XCTAssertEqual(view.editorSlots.map(\.id), oppositeOrder)
        sender.draggingLocation = point(3.45)
        XCTAssertEqual(view.draggingUpdated(sender), .move)
        XCTAssertEqual(view.editorSlots.map(\.id), oppositeOrder, "Small boundary motion must not reverse the arc")
        view.onSlotDrop = { ids, selectedID in model.menuEditor.reorderSlots(ids: ids, selectedID: selectedID) }
        XCTAssertTrue(view.performDragOperation(sender))
        XCTAssertEqual(model.menuEditor.slotIDs, oppositeOrder)
        XCTAssertEqual(model.editor.configuration.menu.slots,
                       [7, 1, 2, 3, 0, 4, 5, 6].map { configuration.menu.slots[$0] })
        model.menuEditor.undoSlotEdit()
        XCTAssertEqual(model.editor.configuration, configuration)
        XCTAssertEqual(model.menuEditor.slotIDs, original.map(\.id))
        model.menuEditor.redoSlotEdit()
        XCTAssertEqual(model.menuEditor.slotIDs, oppositeOrder)

        view.updateEditorSlots(original, appearance: MenuAppearanceConfiguration())
        sender.draggingLocation = point(0)
        XCTAssertEqual(view.draggingEntered(sender), .move)
        sender.draggingLocation = point(3)
        XCTAssertEqual(view.draggingUpdated(sender), .move)
        sender.draggingLocation = point(4)
        XCTAssertEqual(view.draggingUpdated(sender), .move)
        XCTAssertEqual(view.editorSlots.map(\.id), [1, 2, 3, 4, 0, 5, 6, 7].map { original[$0].id })
        sender.draggingLocation = point(4.55)
        XCTAssertEqual(view.draggingUpdated(sender), .move)
        XCTAssertEqual(view.slotDragPlaceholderIndex, 4)
        sender.draggingLocation = point(4.7)
        XCTAssertEqual(view.draggingUpdated(sender), .move)
        XCTAssertEqual(view.slotDragPlaceholderIndex, 5)
        XCTAssertEqual(view.editorSlots.map(\.id), [7, 1, 2, 3, 4, 0, 5, 6].map { original[$0].id })
        view.cancelSlotMovePreview()
    }

    func testAppearanceEditorModeDoesNotExecuteOrEditSlots() throws {
        let actionID = ActionID("appearance-editor-action")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: actionID),
            primaryAction: MenuActionPresentation(
                actionID: actionID,
                title: "Open URL",
                availability: .available
            ),
            alternateActions: []
        )
        let view = RadialMenuView(items: [item], mode: .editor, allowsEditing: false)
        let window = HostWindow(
            contentRect: view.bounds,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = view

        var selectionCount = 0
        var editCount = 0
        var primaryExecutionCount = 0
        var alternateExecutionCount = 0
        view.onEditorSelection = { _ in selectionCount += 1 }
        view.onEditorEditRequested = { _ in editCount += 1 }
        view.onPrimarySelection = { _ in primaryExecutionCount += 1 }
        view.onAlternateSelection = { _ in alternateExecutionCount += 1 }

        let location = NSPoint(x: view.bounds.midX, y: view.bounds.midY + 90)
        let hover = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved,
            location: location,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        ))
        view.mouseMoved(with: hover)
        XCTAssertEqual(view.hoveredIndex, 0)
        XCTAssertFalse(view.acceptsFirstResponder)
        XCTAssertTrue(view.subviews.isEmpty)
        XCTAssertNil(view.menu(for: hover))

        let click = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: location,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 2,
            pressure: 1
        ))
        view.mouseDown(with: click)
        view.mouseUp(with: click)

        let key = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "\r",
            charactersIgnoringModifiers: "\r",
            isARepeat: false,
            keyCode: UInt16(kVK_Return)
        ))
        view.keyDown(with: key)

        // The preview may raise the Slot under the pointer, but selects
        // nothing in the Menu Editor, edits nothing and runs nothing.
        XCTAssertEqual(selectionCount, 0)
        XCTAssertEqual(editCount, 0)
        XCTAssertEqual(primaryExecutionCount, 0)
        XCTAssertEqual(alternateExecutionCount, 0)
    }

    func testDoubleClickingAnOccupiedEditorSlotRequestsEdit() throws {
        let actionID = ActionID("editor-action")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: actionID),
            primaryAction: MenuActionPresentation(
                actionID: actionID,
                title: "Open URL",
                availability: .available
            ),
            alternateActions: []
        )
        let view = RadialMenuView(items: [item], mode: .editor)
        let window = HostWindow(
            contentRect: view.bounds,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        var editedIndex: Int?
        view.onEditorEditRequested = { editedIndex = $0 }

        let location = NSPoint(x: view.bounds.midX, y: view.bounds.midY + 90)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type,
                location: location,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 2,
                pressure: 1
            ))
            if type == .leftMouseDown {
                view.mouseDown(with: event)
            } else {
                view.mouseUp(with: event)
            }
        }

        XCTAssertEqual(editedIndex, 0)
    }

    func testCommandEOpensTheFocusedEditorSlotConfiguration() throws {
        let actionID = ActionID("editor-action")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: actionID),
            primaryAction: MenuActionPresentation(
                actionID: actionID,
                title: "Open URL",
                availability: .available
            ),
            alternateActions: []
        )
        let view = RadialMenuView(items: [item], mode: .editor)
        let window = HostWindow(
            contentRect: view.bounds,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        view.selectEditorItem(at: 0)
        var editedIndex: Int?
        view.onEditorEditRequested = { editedIndex = $0 }

        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "e",
            charactersIgnoringModifiers: "e",
            isARepeat: false,
            keyCode: UInt16(kVK_ANSI_E)
        ))
        view.keyDown(with: event)

        XCTAssertEqual(editedIndex, 0)
    }

    func testEditorContextMenuRequestsDeletionForAnOccupiedSlot() throws {
        let editor = try makeEditor()
        try editor.addEmptySlot()
        let slots = MenuPresentationFactory.makeSlots(configuration: editor.configuration,
                                                      plugins: editor.installedPlugins)
        let view = RadialMenuView(slots: slots, mode: .editor)
        let window = HostWindow(
            contentRect: view.bounds,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        var selectedIndex: Int?
        var deletedIndex: Int?
        view.onEditorSelection = { selectedIndex = $0 }
        view.onEditorSlotDeleteRequested = { deletedIndex = $0 }

        let location = NSPoint(x: view.bounds.midX, y: view.bounds.midY + 90)
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: location,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
        let menu = try XCTUnwrap(view.menu(for: event))

        XCTAssertEqual(selectedIndex, 0)
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "-" : $0.title }, ["Edit Slot", "-", "Delete Slot"],
                       "Only what it does: the Slot is selected behind it")
        assertFollowsTheIconRule(menu)
        let deleteItem = try XCTUnwrap(menu.items.first { $0.title == "Delete Slot" })
        XCTAssertTrue(deleteItem.isEnabled)

        _ = NSApp.sendAction(
            try XCTUnwrap(deleteItem.action),
            to: deleteItem.target,
            from: deleteItem
        )

        XCTAssertEqual(deletedIndex, 0)
    }

    func testSlotsCannotBeDeletedWhereTheEditorDoesNotArrangeThem() throws {
        let editor = try makeEditor()
        try editor.addEmptySlot()
        let slots = MenuPresentationFactory.makeSlots(configuration: editor.configuration,
                                                      plugins: editor.installedPlugins)
        let view = RadialMenuView(slots: slots, mode: .editor)
        view.updateEditorSlots(slots.map { EditorMenuSlot(id: UUID(), presentation: $0) },
                               appearance: MenuAppearanceConfiguration(), allowsArrangement: false)
        let window = HostWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: NSPoint(x: view.bounds.midX, y: view.bounds.midY + 90),
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        ))

        let menu = try XCTUnwrap(view.menu(for: event))

        let deleteItem = try XCTUnwrap(menu.items.first { $0.title == "Delete Slot" })
        XCTAssertFalse(deleteItem.isEnabled)
        XCTAssertEqual(deleteItem.toolTip, "Slots are deleted in the default Menu")
    }

    func testMenuSlotTitleFollowsPresetUntilItIsRenamed() throws {
        let editor = try makeEditor()
        var slots = MenuPresentationFactory.makeSlots(
            configuration: editor.configuration,
            plugins: editor.installedPlugins
        )
        XCTAssertEqual(slots[0].title, "Fixture")

        try editor.configureMenuItem(
            at: 0,
            pluginID: PluginID("com.spinnet.fixture"),
            primaryCommandID: CommandID("fixture.transform_text"),
            alternateCommandIDs: [CommandID("fixture.open")],
            inputs: [CommandID("fixture.open"): .string("https://spinnet.dev")]
        )
        slots = MenuPresentationFactory.makeSlots(
            configuration: editor.configuration,
            plugins: editor.installedPlugins
        )
        XCTAssertEqual(slots[0].title, "Fixture")

        try editor.renameMenuItem(at: 0, name: "Research")
        slots = MenuPresentationFactory.makeSlots(
            configuration: editor.configuration,
            plugins: editor.installedPlugins
        )
        XCTAssertEqual(slots[0].title, "Research")

        try editor.renameMenuItem(at: 0, name: nil)
        slots = MenuPresentationFactory.makeSlots(
            configuration: editor.configuration,
            plugins: editor.installedPlugins
        )
        XCTAssertEqual(slots[0].title, "Fixture")
    }

    func testEditButtonsFindTheirSlotsAgainWhenTheCanvasIsSizedAfterAnUpdate() throws {
        // SwiftUI updates a hosted view before it has given the view its size,
        // so the in-slot Edit controls can be placed against an empty canvas.
        // Nothing updates them again afterwards, so they have to follow the
        // Menu themselves once the real canvas arrives.
        let slots = try (0..<6).map { index in
            EditorMenuSlot(id: UUID(), presentation: try occupiedSlot(named: "Slot \(index)"))
        }
        let view = RadialMenuView(
            slots: slots.map(\.presentation),
            mode: .editor,
            allowsEditing: true,
            previewScale: 1.24,
            previewCanvasDiameter: 432
        )

        view.setFrameSize(.zero)
        view.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        view.setFrameSize(NSSize(width: 432, height: 432))

        for button in view.subviews.compactMap({ $0 as? NSButton }) {
            XCTAssertEqual(
                button.frame,
                view.editorEditButtonRect(at: button.tag),
                "The Edit control of Slot \(button.tag + 1) should sit in its Slot"
            )
            XCTAssertTrue(
                view.bounds.contains(button.frame),
                "The Edit control of Slot \(button.tag + 1) should stay on the Menu"
            )
        }
    }

    func testEditButtonsStayInTheirSlotsWhileSettingsPagesAreSwitched() throws {
        // Every switch to the Menu page builds the Editor Mode Menu again, and
        // SwiftUI sizes it after it has first updated it. The Edit controls of
        // the Slots the Menu draws have to end up on those Slots every time.
        let editor = try makeEditor()
        for index in 0..<5 {
            let action = try editor.createAction(
                id: ActionID("page-switch-\(index)"),
                pluginID: PluginID("com.spinnet.fixture"),
                commandID: CommandID("fixture.open"),
                input: .string("https://example.com/\(index)")
            )
            try editor.addMenuItem(primaryActionID: action.id)
        }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "editor-mode-page-switch"))
        defaults.removePersistentDomain(forName: "editor-mode-page-switch")
        let controller = SettingsWindowController(editor: editor, defaults: defaults)
        controller.showWindow(nil)
        let contentView = try XCTUnwrap(controller.window?.contentView)

        for round in 0..<4 {
            controller.select(page: .appearance)
            settleSettingsLayout(of: contentView)
            controller.select(page: .menu)
            settleSettingsLayout(of: contentView)

            let menu = try XCTUnwrap(findRadialMenu(in: contentView))
            let buttons = menu.subviews.compactMap { $0 as? NSButton }
            XCTAssertEqual(buttons.count, 6, "Every occupied Slot carries an Edit control")
            for button in buttons {
                XCTAssertEqual(
                    button.frame,
                    menu.editorEditButtonRect(at: button.tag),
                    "Slot \(button.tag + 1) lost its Edit control on page switch \(round + 1)"
                )
            }
        }
    }

    func testEditButtonsSurviveACanvasChangeThatArrivesWithFewerSlots() throws {
        // update(slots:appearance:) resizes the Menu before it rebuilds the
        // Edit controls, so the controls of the Slots that just went away are
        // still around while the canvas changes.
        let slots = try (0..<6).map { try occupiedSlot(named: "Slot \($0)") }
        let view = RadialMenuView(slots: slots, mode: .editor)

        view.update(
            slots: Array(slots.prefix(3)),
            appearance: MenuAppearanceConfiguration(menuSize: "100")
        )

        let buttons = view.subviews.compactMap { $0 as? NSButton }
        XCTAssertEqual(buttons.count, 3, "A Slot that is gone keeps no Edit control")
        for button in buttons {
            XCTAssertEqual(
                button.frame,
                view.editorEditButtonRect(at: button.tag),
                "The Edit control of Slot \(button.tag + 1) should sit in its Slot"
            )
        }
    }

    private func occupiedSlot(named title: String) throws -> MenuSlotPresentation {
        let actionID = ActionID("canvas-\(title)")
        return .occupied(MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: actionID),
            primaryAction: MenuActionPresentation(
                actionID: actionID,
                title: title,
                availability: .available
            ),
            alternateActions: []
        ))
    }

    /// Lets SwiftUI finish the layout pass that follows a page switch.
    private func settleSettingsLayout(of contentView: NSView) {
        contentView.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        contentView.layoutSubtreeIfNeeded()
    }

    func testUnavailableResourceKeepsPresetTitleAndAnnotatesTheAction() throws {
        let actionID = ActionID("missing-resource")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: actionID),
            primaryAction: MenuActionPresentation(
                actionID: actionID,
                title: "Open File",
                availability: .unavailable(.resourceMissing)
            ),
            alternateActions: [],
            defaultTitle: "Open File"
        )

        XCTAssertEqual(MenuSlotPresentation.occupied(item).title, "Open File")
        XCTAssertEqual(
            item.primaryAction.displayTitle,
            "Open File (Unavailable: Referenced resource is missing)"
        )
    }

    /// A Menu made again, as switching Settings pages does, raises the
    /// selected Slot only when the pointer is on it (round 8 report).
    func testAMenuMadeAgainDoesNotRaiseASlotThePointerIsNotOn() throws {
        let slots = (0..<4).map { index -> MenuSlotPresentation in
            let actionID = ActionID("again-\(index)")
            return .occupied(MenuItemPresentation(
                configuration: try! MenuItemConfiguration(primaryActionID: actionID),
                primaryAction: MenuActionPresentation(actionID: actionID, title: "Item \(index)", availability: .available),
                alternateActions: []))
        }
        let view = RadialMenuView(slots: slots, mode: .editor)
        view.selectEditorItem(at: 1)
        XCTAssertTrue(view.editorShowsSelection)
        // Away from the pointer, wherever it is.
        let pointer = NSEvent.mouseLocation
        let origin = NSPoint(x: pointer.x > 900 ? pointer.x - 800 : pointer.x + 400, y: pointer.y)
        let window = HostWindow(contentRect: NSRect(origin: origin, size: view.bounds.size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.contentView = view
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        XCTAssertEqual(view.selectedIndex, 1, "The selection stays the keyboard's target")
        XCTAssertFalse(view.editorShowsSelection, "but is not shown raised under no pointer")
    }
}
