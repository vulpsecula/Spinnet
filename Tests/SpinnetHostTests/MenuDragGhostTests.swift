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

    /// The chip trailed the pointer by some 30 ms: each frame closed only a
    /// part of the way.
    func testTheChipIsAtThePointerWithTheNextFrame() throws {
        let (window, ghost) = try begin()
        defer { ghost.cancel(); window.close() }
        for point in [NSPoint(x: 120, y: 80), NSPoint(x: 480, y: 310)] {
            ghost.move(toScreen: window.convertPoint(toScreen: point))
            ghost.tick()
            XCTAssertEqual(ghost.position.x, point.x, accuracy: 0.001)
            XCTAssertEqual(ghost.position.y, 400 - point.y, accuracy: 0.001)
        }
    }

    /// A window that is not shown gets no frames from the display. The drag
    /// still ends there, or its card stays dimmed.
    func testADragEndsInAWindowThatIsNotShown() throws {
        let window = HostWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                                styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        var ended = false
        let ghost = try XCTUnwrap(MenuDragGhost.begin(in: window, icon: nil, title: "Keep Awake", at: .zero, onEnd: { ended = true }))
        XCTAssertFalse(window.isVisible)
        ghost.cancel()
        let deadline = Date().addingTimeInterval(2)
        while !ended, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertTrue(ended)
        XCTAssertNil(MenuDragGhost.current)
    }

    /// The drag names what letting go does with every event; its label is
    /// made again only when that changes.
    func testTheLabelIsMadeOnceForTheSameAnswer() throws {
        let (window, ghost) = try begin()
        defer { ghost.cancel(); window.close() }
        func label() -> NSAttributedString? {
            func texts(_ layer: CALayer) -> [CATextLayer] {
                ((layer as? CATextLayer).map { [$0] } ?? []) + (layer.sublayers ?? []).flatMap(texts)
            }
            let all = window.contentView?.subviews.last?.layer.map(texts) ?? []
            return all.compactMap { $0.string as? NSAttributedString }.first { $0.string.hasPrefix("Move") }
        }
        ghost.show(label: "Move to Slot 2")
        let first = try XCTUnwrap(label())
        ghost.show(label: "Move to Slot 2")
        XCTAssertTrue(label() === first)
        ghost.show(label: "Move to Slot 3")
        XCTAssertEqual(label()?.string, "Move to Slot 3")
    }

    private func begin() throws -> (HostWindow, MenuDragGhost) {
        let window = HostWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                                styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return (window, try XCTUnwrap(MenuDragGhost.begin(in: window, icon: nil, title: "Keep Awake",
                                                          at: window.convertPoint(toScreen: NSPoint(x: 300, y: 200)))))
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
