import AppKit
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

@MainActor
final class MenuDragGhostTests: XCTestCase {
    /// Over the remove well at the stage's foot the label under the chip
    /// would leave the window and be cut off: it goes over the chip instead.
    func testTheLabelStaysInTheWindowAtItsFoot() throws {
        let window = HostWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            MenuDragGhost.current?.cancel()
            window.close()
        }
        let height = try XCTUnwrap(window.contentView).bounds.height

        let low = try XCTUnwrap(MenuDragGhost.begin(in: window, icon: nil, title: "Keep Awake",
                                                    at: window.convertPoint(toScreen: NSPoint(x: 300, y: 36))))
        low.show(label: "Remove Slot", tone: .removal, compact: true, shrinks: true)
        XCTAssertLessThanOrEqual(low.labelFrame.maxY, height)
        XCTAssertLessThan(low.labelFrame.maxY, height - 36, "The label is over the chip")

        let middle = try XCTUnwrap(MenuDragGhost.begin(in: window, icon: nil, title: "Keep Awake",
                                                       at: window.convertPoint(toScreen: NSPoint(x: 300, y: 200))))
        middle.show(label: "Move to Slot 2")
        XCTAssertGreaterThan(middle.labelFrame.minY, height - 200, "The label is under the chip")
    }
}

@MainActor
final class SlotRemoveWellTests: XCTestCase {
    /// Grown to 1.08 under a dragged Slot, the capsule and its shadow were
    /// cut square at the view's edges. They now fit inside the view.
    func testTheHotCapsuleAndItsShadowFitInsideTheWell() {
        let well = SlotRemoveWellView()
        well.frame = NSRect(origin: .zero, size: well.intrinsicContentSize)
        well.layoutSubtreeIfNeeded()
        let capsule = well.capsuleFrame
        XCTAssertEqual(capsule.height, 44)
        let grown = capsule.insetBy(dx: -capsule.width * (SlotRemoveWellView.hotScale - 1) / 2,
                                    dy: -capsule.height * (SlotRemoveWellView.hotScale - 1) / 2)
        let drawn = grown.insetBy(dx: -SlotRemoveWellView.shadowRadius,
                                  dy: -(SlotRemoveWellView.shadowRadius + SlotRemoveWellView.shadowDrop))
        XCTAssertTrue(well.bounds.contains(drawn), "\(drawn) leaves \(well.bounds)")
    }
}
