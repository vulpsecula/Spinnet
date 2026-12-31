import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class PluginCollectionLayoutTests: XCTestCase {
    private var home: JSONValue {
        let items = (0..<10).map { index -> JSONValue in
            .object(["id": .string("item-\(index)"), "title": .string("Destination \(index)"), "subtitle": .string("Open this section")])
        }
        let destinations: JSONValue = .object([
            "kind": .string("list"), "id": .string("destinations"), "selected": .string("item-3"),
            "sections": .array([.object(["id": .string("sections"), "title": .string("Sections"), "items": .array(items)])])
        ])
        return .object([
            "id": .string("home"), "title": .string("Home"), "resizable": .bool(true),
            "content": .array([
                .object(["kind": .string("text"), "id": .string("heading"), "text": .string("Choose a section")]), destinations])
        ])
    }

    @MainActor
    func testAListReservesTheLegacyScrollerUntilAllRowsFit() throws {
        let window = makeKeyboardWindow(size: NSSize(width: 416, height: 200))
        defer { window.close() }
        let harness = try PageHarness()
        try harness.open(home)
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        let scroll = PageCollectionScrollView(model: model)
        scroll.scrollerStyle = .legacy
        scroll.update(try XCTUnwrap(model.collection))
        XCTAssertLessThan(scroll.contentView.bounds.width, scroll.bounds.width, "Reserve room before the first window layout")
        window.contentView = scroll
        let layout = try XCTUnwrap(scroll.collectionView.collectionViewLayout)
        for height: CGFloat in [200, 700, 200] {
            window.setContentSize(NSSize(width: 416, height: height))
            scroll.layoutSubtreeIfNeeded()
            scroll.collectionView.layoutSubtreeIfNeeded()
            let row = try XCTUnwrap(layout.layoutAttributesForItem(at: IndexPath(item: 0, section: 0)))
            let width = scroll.contentView.bounds.width
            XCTAssertEqual(scroll.verticalScroller?.isHidden, height == 700)
            XCTAssertEqual(row.frame.width, width, accuracy: 0.5)
            XCTAssertEqual(model.selectedItem, "item-3")
        }
    }

    func testReturningFromPageWithoutCollectionKeepsRowsFullWidthAndSelection() throws {
        _ = NSApplication.shared
        let harness = try PageHarness()
        let home = self.home
        let child: JSONValue = .object([
            "id": .string("cleanup"), "title": .string("Clean Up"), "resizable": .bool(true),
            "content": .array([.object(["kind": .string("text"), "id": .string("help"), "text": .string("Choose what to clean")])])
        ])
        try harness.open(home)
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        let panel = PluginViewPanelWindow(pageModel: model)
        panel.resizing = model.page.resizing
        panel.show(near: NSPoint(x: 400, y: 700))
        defer { panel.close() }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        for width in [CGFloat(560), 900, 440] {
            panel.simulateUserResize(to: NSRect(origin: NSPoint(x: 100, y: 100), size: NSSize(width: width, height: 600)))
            settle()
            for _ in 0..<2 {
                try harness.sessions.actionAnswered(harness.action(), with: .object(["page": child, "state": .null]))
                settle()
                try harness.sessions.actionAnswered(harness.action(), with: .object(["page": home, "state": .null]))
                settle()
                let root = try XCTUnwrap(panel.contentView)
                let scroll = try XCTUnwrap(descendants(root).compactMap { $0 as? PageCollectionScrollView }.first)
                let collection = scroll.collectionView
                let visibleWidth = scroll.contentView.bounds.width
                let scrolls = collection.frame.height > scroll.contentView.bounds.height + 0.5
                XCTAssertEqual(scroll.verticalScroller?.isHidden, !scrolls)
                let scrollBar = scroll.scrollerStyle == .legacy && scrolls
                    ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
                let card = try XCTUnwrap(scroll.superview as? PageCollectionCardView)
                let margins = 2 * (card.showsCard ? PluginUIStyle.surfaceLane : PluginUIStyle.textLane)
                let cardInset = card.showsCard ? scroll.frame.minX * 2 : 0
                XCTAssertEqual(visibleWidth, width - margins - cardInset - scrollBar, accuracy: 1,
                               "The viewport must follow the current window width")
                let layout = try XCTUnwrap(collection.collectionViewLayout)
                let rows = layout.layoutAttributesForElements(in: collection.visibleRect).filter { $0.representedElementCategory == .item }
                XCTAssertFalse(rows.isEmpty)
                for row in rows {
                    XCTAssertEqual(row.frame.minX, 0, accuracy: 1, "Return at window width \(width) must keep rows leading-aligned")
                    XCTAssertEqual(row.frame.width, visibleWidth, accuracy: 1, "Return must use the current viewport rather than the initial 412-point width")
                }
                for cell in collection.visibleItems() {
                    XCTAssertEqual(cell.view.frame.minX, 0, accuracy: 1)
                    XCTAssertEqual(cell.view.frame.width, visibleWidth, accuracy: 1)
                }
                XCTAssertEqual(model.selectedItem, "item-3", "Relayout must preserve the cached page selection")
            }
        }
    }
}
