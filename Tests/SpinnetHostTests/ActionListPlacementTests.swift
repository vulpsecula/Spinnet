import AppKit
import Carbon
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class ActionListPlacementTests: XCTestCase {
    private struct Opened {
        let menu: MenuPresentationController
        let panel: NSWindow
        let view: RadialMenuView
    }

    func testTheActionListOpensAtTheRightClickAndTheMenuStaysInPlace() throws {
        for screen in NSScreen.screens {
            let area = screen.usableFrame
            let pointers = [CGPoint(x: area.midX, y: area.midY), CGPoint(x: area.minX + 1, y: area.minY + 1),
                            CGPoint(x: area.maxX - 1, y: area.maxY - 1)]
            for size in MenuAppearanceConfiguration.Size.allCases {
                for pointer in pointers {
                    let opened = try open(at: pointer, size: size)
                    defer { opened.menu.dismiss() }
                    var shown: CGPoint?
                    opened.menu.presentActionMenu = { _, point, view in shown = self.onScreen(point, in: view) }
                    let frame = opened.panel.frame
                    for index in 0..<8 {
                        let center = CGPoint(x: opened.view.bounds.midX, y: opened.view.bounds.midY)
                        let item = opened.view.geometryLayout.itemCenter(index: index, center: center)
                        let click = CGPoint(x: item.x + 7, y: item.y - 5)
                        let clicked = onScreen(click, in: opened.view)
                        shown = nil

                        opened.view.rightMouseUp(with: try XCTUnwrap(NSEvent.mouseEvent(
                            with: .rightMouseUp, location: opened.view.convert(click, to: nil), modifierFlags: [],
                            timestamp: 0, windowNumber: opened.panel.windowNumber, context: nil,
                            eventNumber: 0, clickCount: 1, pressure: 0)))

                        let point = try XCTUnwrap(shown)
                        XCTAssertEqual(point.x, clicked.x, accuracy: 0.01)
                        XCTAssertEqual(point.y, clicked.y, accuracy: 0.01)
                        XCTAssertEqual(opened.panel.frame, frame, "the Menu must not move under the pointer")
                    }
                }
            }
        }
    }

    func testTheKeyboardOpensTheActionListAtItsMenuItem() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let opened = try open(at: CGPoint(x: screen.usableFrame.midX, y: screen.usableFrame.midY))
        defer { opened.menu.dismiss() }
        var shown: CGPoint?
        opened.menu.presentActionMenu = { _, point, _ in shown = point }
        let center = CGPoint(x: opened.view.bounds.midX, y: opened.view.bounds.midY)
        let item = opened.view.geometryLayout.itemCenter(index: 2, center: center)
        opened.view.updateRuntimeSelection(at: item)

        opened.view.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .option, timestamp: 0,
            windowNumber: opened.panel.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: UInt16(kVK_Return))))

        XCTAssertEqual(shown, item)
    }

    private func onScreen(_ point: CGPoint, in view: NSView) -> CGPoint {
        view.window!.convertPoint(toScreen: view.convert(point, to: nil))
    }

    private func open(at pointer: CGPoint, size: MenuAppearanceConfiguration.Size = .medium) throws -> Opened {
        _ = NSApplication.shared
        let slots: [MenuSlotPresentation] = try (0..<8).map { index in
            let primary = ActionID("primary-\(index)"), alternate = ActionID("alternate-\(index)")
            return .occupied(MenuItemPresentation(
                configuration: try MenuItemConfiguration(primaryActionID: primary, alternateActionIDs: [alternate]),
                primaryAction: MenuActionPresentation(actionID: primary, title: "Primary", availability: .available),
                alternateActions: [MenuActionPresentation(actionID: alternate, title: "Alternate",
                                                          availability: .available)]))
        }
        let menu = MenuPresentationController(items: slots, appearance: MenuAppearanceConfiguration(menuSize: size.rawValue))
        menu.onRefresh = { _ in slots }
        menu.open(at: pointer)
        let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
        let view = try XCTUnwrap(panel.contentView?.subviews.compactMap { $0 as? RadialMenuView }.first)
        return Opened(menu: menu, panel: panel, view: view)
    }
}
