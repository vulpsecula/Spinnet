import AppKit
import Carbon
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class AlternateRingTests: XCTestCase {
    /// Returning from the ring to the Menu closes it, and the blur behind
    /// the Menu must be cut back to the Menu alone: a stale cut left a grey
    /// ring of glass where the Alternate Actions had been.
    func testClosingTheRingCutsTheGlassBackToTheMenu() throws {
        _ = NSApplication.shared
        let primary = ActionID("primary")
        let alternate = ActionID("alternate")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: [alternate]),
            primaryAction: MenuActionPresentation(actionID: primary, title: "Primary", availability: .available),
            alternateActions: [MenuActionPresentation(actionID: alternate, title: "Alternate", availability: .available)])
        let view = RadialMenuView(slots: [.occupied(item), .occupied(item)])
        view.alternateActionMode = .alternateRing
        var cuts: [NSRect] = []
        view.onGlassShapeChange = { cuts.append(view.glassShape.boundingBoxOfPath) }
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let layout = view.geometryLayout
        let slot = CGPoint(x: center.x, y: center.y + layout.itemCenterRadius)
        view.updateRuntimeSelection(at: slot)
        let ring = try XCTUnwrap(layout.alternateRing(itemIndex: 0, actionCount: 1))
        view.updateRuntimeSelection(at: ring.actionCenter(index: 0, center: center))
        XCTAssertEqual(view.alternateRingItemIndex, 0)
        let open = try XCTUnwrap(cuts.last)
        XCTAssertGreaterThan(open.maxY, center.y + layout.outerRadius * 241 / 213, "the cut includes the open ring")

        view.updateRuntimeSelection(at: slot)
        XCTAssertNil(view.alternateRingItemIndex)
        let closed = try XCTUnwrap(cuts.last)
        XCTAssertLessThan(closed.maxY, center.y + layout.outerRadius * 241 / 213, "the cut no longer holds the ring")
    }

    func testRightClickStillOpensTheActionListByDefault() throws {
        _ = NSApplication.shared
        let primary = ActionID("primary")
        let alternate = ActionID("alternate")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: [alternate]),
            primaryAction: MenuActionPresentation(actionID: primary, title: "Primary", availability: .available),
            alternateActions: [MenuActionPresentation(actionID: alternate, title: "Alternate", availability: .available)])
        let view = RadialMenuView(slots: [.occupied(item)])
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let point = CGPoint(x: center.x, y: center.y + view.geometryLayout.itemCenterRadius)
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseUp, location: point, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        var selected: Int?
        view.onAlternateSelection = { selected = $0 }
        view.rightMouseUp(with: event)
        XCTAssertEqual(selected, 0)
        XCTAssertNil(view.alternateRingItemIndex)
    }
    func testUnavailableAlternatesDoNotRunAndAnItemWithoutAlternatesHasNoRing() throws {
        _ = NSApplication.shared
        let primary = ActionID("primary")
        let alternate = ActionID("alternate")
        let configuration = try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: [alternate])
        let item = MenuItemPresentation(configuration: configuration,
            primaryAction: MenuActionPresentation(actionID: primary, title: "Primary", availability: .available),
            alternateActions: [MenuActionPresentation(actionID: alternate, title: "Unavailable",
                availability: .unavailable(.externalAppConnectionRequired("App")))])
        let view = RadialMenuView(slots: [.occupied(item)])
        view.alternateActionMode = .alternateRing
        var chosen: ActionID?
        view.onAlternateActionSelection = { _, action in chosen = action }
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let layout = view.geometryLayout
        view.updateRuntimeSelection(at: CGPoint(x: center.x, y: center.y + layout.itemCenterRadius))
        let ring = try XCTUnwrap(layout.alternateRing(itemIndex: 0, actionCount: 1))
        view.updateRuntimeSelection(at: ring.actionCenter(index: 0, center: center))
        XCTAssertEqual(view.alternateRingItemIndex, 0)
        view.commitRuntimeSelection()
        XCTAssertNil(chosen)

        let noAlternates = MenuItemPresentation(configuration: try MenuItemConfiguration(primaryActionID: primary),
            primaryAction: item.primaryAction, alternateActions: [])
        let other = RadialMenuView(slots: [.occupied(noAlternates)])
        other.alternateActionMode = .alternateRing
        let otherCenter = CGPoint(x: other.bounds.midX, y: other.bounds.midY)
        other.updateRuntimeSelection(at: CGPoint(x: otherCenter.x, y: otherCenter.y + other.geometryLayout.outerRadius + 1))
        XCTAssertNil(other.alternateRingItemIndex)
    }
    func testDragReleaseRunsTheAlternateOrCancelsOutsideAtEachMenuSize() throws {
        _ = NSApplication.shared
        let primary = ActionID("primary")
        let alternate = ActionID("alternate")
        let configuration = try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: [alternate])
        let item = MenuItemPresentation(configuration: configuration,
            primaryAction: MenuActionPresentation(actionID: primary, title: "Primary", availability: .available),
            alternateActions: [MenuActionPresentation(actionID: alternate, title: "Alternate", availability: .available)])
        let screen = try XCTUnwrap(NSScreen.main)
        for size in ["50", "Small", "Medium", "Large"] {
            let menu = MenuPresentationController(items: [.occupied(item)],
                appearance: MenuAppearanceConfiguration(menuSize: size), alternateActionMode: .alternateRing)
            defer { menu.dismiss() }
            var chosen: ActionID?
            menu.onPrimaryAction = { chosen = $0 }
            menu.onActionMenuSelection = { chosen = $0 }
            menu.open(at: CGPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY))
            var snapshot = menu.geometrySnapshot
            var center = CGPoint(x: snapshot.overlayFrame.midX, y: snapshot.overlayFrame.midY)
            menu.updateGesture(at: CGPoint(x: center.x, y: center.y + snapshot.layout.itemCenterRadius))
            let ring = try XCTUnwrap(snapshot.layout.alternateRing(itemIndex: 0, actionCount: 1))
            menu.finishGesture(at: ring.actionCenter(index: 0, center: center))
            XCTAssertEqual(chosen, alternate, "Menu Size \(size)")
            XCTAssertFalse(menu.isOpen)

            chosen = nil
            menu.open(at: CGPoint(x: screen.visibleFrame.minX, y: screen.visibleFrame.minY))
            snapshot = menu.geometrySnapshot
            XCTAssertGreaterThanOrEqual(snapshot.overlayFrame.minX, screen.visibleFrame.minX - 0.01)
            XCTAssertGreaterThanOrEqual(snapshot.overlayFrame.minY, screen.visibleFrame.minY - 0.01)
            XCTAssertLessThanOrEqual(snapshot.overlayFrame.maxX, screen.visibleFrame.maxX + 0.01)
            XCTAssertLessThanOrEqual(snapshot.overlayFrame.maxY, screen.visibleFrame.maxY + 0.01)
            center = CGPoint(x: snapshot.overlayFrame.midX, y: snapshot.overlayFrame.midY)
            menu.updateGesture(at: CGPoint(x: center.x, y: center.y + snapshot.layout.itemCenterRadius))
            menu.finishGesture(at: CGPoint(x: center.x, y: center.y + snapshot.layout.alternateRingOuterRadius + 5))
            XCTAssertNil(chosen, "Releasing beyond the ring cancels at Menu Size \(size)")
            XCTAssertFalse(menu.isOpen)
        }
    }
    func testRightClickOpensTheRingAndReturningInsideClosesIt() throws {
        _ = NSApplication.shared
        let primary = ActionID("primary")
        let alternate = ActionID("alternate")
        let configuration = try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: [alternate])
        let item = MenuItemPresentation(configuration: configuration,
            primaryAction: MenuActionPresentation(actionID: primary, title: "Primary", availability: .available),
            alternateActions: [MenuActionPresentation(actionID: alternate, title: "Alternate", availability: .available)])
        let view = RadialMenuView(slots: [.occupied(item)])
        view.alternateActionMode = .alternateRing
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let point = CGPoint(x: center.x, y: center.y + view.geometryLayout.itemCenterRadius)
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseUp, location: point, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        view.rightMouseUp(with: event)
        XCTAssertEqual(view.alternateRingItemIndex, 0)
        view.updateRuntimeSelection(at: point)
        XCTAssertNil(view.alternateRingItemIndex)
    }
    func testKeyboardDoesNotOpenOrSelectTheAlternateRing() throws {
        _ = NSApplication.shared
        let primary = ActionID("primary")
        let alternate = ActionID("alternate")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: [alternate]),
            primaryAction: MenuActionPresentation(actionID: primary, title: "Primary", availability: .available),
            alternateActions: [MenuActionPresentation(actionID: alternate, title: "Alternate", availability: .available)])
        let view = RadialMenuView(slots: [.occupied(item), .occupied(item)])
        view.alternateActionMode = .alternateRing
        var chosen: ActionID?
        view.onAlternateActionSelection = { _, action in chosen = action }
        func press(_ code: Int, flags: NSEvent.ModifierFlags = []) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)))
            view.keyDown(with: event)
        }
        try press(kVK_Return, flags: .option)
        XCTAssertNil(view.alternateRingItemIndex)

        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        view.updateRuntimeSelection(at: CGPoint(x: center.x, y: center.y + view.geometryLayout.itemCenterRadius))
        let ring = try XCTUnwrap(view.geometryLayout.alternateRing(itemIndex: 0, actionCount: 1))
        view.updateRuntimeSelection(at: ring.actionCenter(index: 0, center: center))
        XCTAssertEqual(view.alternateRingItemIndex, 0)
        try press(kVK_RightArrow)
        XCTAssertNil(view.alternateRingItemIndex)
        XCTAssertEqual(view.selectedIndex, 1)
        try press(kVK_Return)
        XCTAssertNil(chosen)
    }
    func testDraggingPastAnItemSelectsItsAlternateAtEachMenuSize() throws {
        _ = NSApplication.shared
        let primary = ActionID("primary")
        let alternate = ActionID("alternate")
        let configuration = try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: [alternate])
        let slot = MenuSlotPresentation.occupied(MenuItemPresentation(
            configuration: configuration,
            primaryAction: MenuActionPresentation(actionID: primary, title: "Primary", availability: .available),
            alternateActions: [MenuActionPresentation(actionID: alternate, title: "Alternate", availability: .available)]
        ))
        for size in ["50", "Small", "Medium", "Large"] {
            let view = RadialMenuView(slots: [slot])
            view.applyAppearance(MenuAppearanceConfiguration(menuSize: size))
            view.alternateActionMode = .alternateRing
            var chosen: ActionID?
            view.onAlternateActionSelection = { _, action in chosen = action }
            let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            let layout = view.geometryLayout
            view.updateRuntimeSelection(at: CGPoint(x: center.x, y: center.y + layout.itemCenterRadius))
            let ring = try XCTUnwrap(layout.alternateRing(itemIndex: 0, actionCount: 1))
            view.updateRuntimeSelection(at: ring.actionCenter(index: 0, center: center))
            view.commitRuntimeSelection()
            XCTAssertEqual(chosen, alternate, "Menu Size \(size)")
        }
    }

    /// A key beside the Menu is narrower than its arc is long: "Restore
    /// Window" and "Recognize Text/QR" once ran past theirs. Wherever a key
    /// lies, its title and icon stay on it.
    func testTitlesAndIconsStayOnTheirKeyAllRoundTheMenu() throws {
        let titles = ["Restore Window", "Recognize Text/QR", "Replace Selection", "Show Translation History", "Maximize",
                      "识别文字与二维码", "重新打开关闭的标签页"]
        for size in ["50", "Medium", "Large"] {
            for slotCount in [1, 4, 7, 8, 12] {
                for actionCount in [1, 2, 3, 5] {
                    for slot in 0..<slotCount {
                        let shown = (0..<actionCount).map { titles[(slot + $0) % titles.count] }
                        let view = try openRing(titles: shown, slot: slot, slotCount: slotCount, size: size)
                        for (action, key) in view.alternateKeyPaths.enumerated() {
                            let place = "\(shown[action]), \(action + 1) of \(actionCount) on Slot \(slot + 1) of \(slotCount), Menu Size \(size)"
                            let isRaised = view.isAlternateRaised(action, of: slot)
                            let lines = view.alternateRingTitle(at: action, of: slot, isRaised: isRaised)
                            XCTAssertTrue((1...2).contains(lines.count), place)
                            // The letters: a line's top and foot are empty.
                            for rect in lines.map({ $0.rect.insetBy(dx: 0, dy: 1.5) }) + [try XCTUnwrap(view.alternateRingIcon(at: action)).rect] {
                                for corner in [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                                               CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)]
                                where !key.contains(corner) {
                                    XCTFail("\(corner) is off the key: \(place)")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// The places seen while recording the App, at the usual Menu Size.
    func testTitlesTooLongForTheirKeyTakeTwoLines() throws {
        func lines(_ titles: [String], action: Int, slot: Int) throws -> [String] {
            let view = try openRing(titles: titles, slot: slot, slotCount: 7, size: "Medium")
            let font = MenuAppearanceConfiguration.defaultConfiguration.titleFont(ofSize: 12, weight: .semibold)
            return view.alternateRingTitle(at: action, of: slot, isRaised: false).map { line in
                XCTAssertGreaterThanOrEqual(line.rect.width, (line.text as NSString).size(withAttributes: [.font: font]).width, line.text)
                return line.text
            }
        }
        XCTAssertEqual(try lines(["Maximize", "Center", "Restore Window"], action: 2, slot: 5), ["Restore", "Window"])
        XCTAssertEqual(try lines(["Capture Area", "Recognize Text/QR"], action: 1, slot: 1), ["Recognize", "Text/QR"])
        XCTAssertEqual(try lines(["Translate", "History", "Replace Selection"], action: 2, slot: 4), ["Replace", "Selection"])
        XCTAssertEqual(try lines(["Open Selection as URL"], action: 0, slot: 0), ["Open Selection as URL"], "room for one line")
    }

    private func openRing(titles: [String], slot: Int, slotCount: Int, size: String) throws -> RadialMenuView {
        _ = NSApplication.shared
        let primary = MenuActionPresentation(actionID: ActionID("primary"), title: "Primary", availability: .available)
        let alternates = titles.enumerated().map {
            MenuActionPresentation(actionID: ActionID("alternate-\($0.offset)"), title: $0.element, availability: .available)
        }
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: primary.actionID, alternateActionIDs: alternates.map(\.actionID)),
            primaryAction: primary, alternateActions: alternates)
        let view = RadialMenuView(slots: Array(repeating: .occupied(item), count: slotCount))
        view.applyAppearance(MenuAppearanceConfiguration(menuSize: size))
        view.alternateActionMode = .alternateRing
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        view.updateRuntimeSelection(at: view.geometryLayout.itemCenter(index: slot, center: center))
        let ring = try XCTUnwrap(view.geometryLayout.alternateRing(itemIndex: slot, actionCount: titles.count))
        view.updateRuntimeSelection(at: ring.actionCenter(index: 0, center: center))
        XCTAssertEqual(view.alternateRingItemIndex, slot)
        return view
    }
}
