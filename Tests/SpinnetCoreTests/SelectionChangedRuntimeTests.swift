import Foundation
import XCTest
@testable import SpinnetCore
import SpinnetPluginTestKit

final class SelectionChangedRuntimeTests: XCTestCase {
    private static let browse = NamespacesProbeFixture.fixtures.appendingPathComponent("BrowsePages.spinnetplugin",
                                                                                        isDirectory: true)
    private var helpers: [PluginTestHelper] = []

    override func tearDown() {
        helpers.forEach { $0.shutdown() }
        helpers = []
    }

    private func browse(multiple: Bool = false) throws -> PluginTestPage {
        let helper = try PluginTestHelper()
        helpers.append(helper)
        let page = PluginTestPage("browse.list", of: try PluginUnderTest(packageAt: Self.browse), helper: helper,
                                  input: multiple ? .object(["multiple": .bool(true)]) : .null)
        try page.open()
        return page
    }

    private func detail(_ page: PluginTestPage) -> String? {
        guard case .text(let text)? = page.page?.component("detail") else { return nil }
        return text.text
    }

    private func selectionEvents(_ page: PluginTestPage) -> [[String]] {
        page.events.compactMap { event in
            guard case .selectionChanged(_, _, let items, _) = event else { return nil }
            return items.map(\.id)
        }
    }

    func testTheDetailFollowsTheUsersSelection() throws {
        let page = try browse()
        XCTAssertEqual(page.events, [], "The initial selection is not sent")
        try page.type("draft", into: "note")
        try page.select("bravo")
        XCTAssertEqual(selectionEvents(page), [["bravo"]])
        guard case .selectionChanged(let pageID, let collection, let items, let values)? = page.events.last else {
            return XCTFail("No selection_changed")
        }
        XCTAssertEqual(pageID, "browse")
        XCTAssertEqual(collection, "snippets")
        XCTAssertEqual(items, [PluginPageItemSnapshot(id: "bravo", section: nil, text: "BRAVO")])
        XCTAssertEqual(values, .object(["note": .string("draft")]))
        XCTAssertEqual(detail(page), "BRAVO draft")
        try page.press(.down)
        XCTAssertEqual(detail(page), "CHARLIE draft")
        try page.select("charlie")
        XCTAssertEqual(selectionEvents(page), [["bravo"], ["charlie"]], "A selection where it already was sends nothing")
    }

    func testHoldingAnArrowKeySendsOneEventAfterRelease() throws {
        let page = try browse()
        try page.hold(.down, steps: 3)
        XCTAssertEqual(selectionEvents(page), [["delta"]])
        XCTAssertEqual(page.runs.count, 2, "The start and one run for the whole hold")
    }

    func testAMultipleCollectionSendsTheWholeSelection() throws {
        let page = try browse(multiple: true)
        try page.commandClick("charlie")
        try page.shiftClick("alpha")
        try page.extendSelection(.down)
        XCTAssertEqual(selectionEvents(page), [["alpha", "charlie"], ["alpha", "bravo", "charlie"], ["bravo", "charlie"]])
        XCTAssertEqual(detail(page), "BRAVO,CHARLIE ")
    }

    func testAnswersNeverCauseTheEvent() throws {
        let page = try browse()
        try page.click("Drop First")
        XCTAssertEqual(page.selectedItem?.id, "bravo", "The selection fell back to the item now at its place")
        try page.click("Drop First")
        XCTAssertEqual(selectionEvents(page), [], "Answer-driven changes send nothing")
        try page.doubleClick("delta")
        guard page.events.count >= 2, case .selectionChanged = page.events[page.events.count - 2],
              case .itemAction = page.events[page.events.count - 1] else {
            return XCTFail("selection_changed did not come before the item action: \(page.events)")
        }
        XCTAssertEqual(detail(page), "opened delta")
    }

    func testItsAnswerMayNotRequestAnOperation() throws {
        let page = try browse()
        XCTAssertThrowsError(try page.select("danger")) { error in
            guard case PluginRuntimeError.protocolViolation(let message) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(message, "The script's answer to selection_changed requests an operation; only an answer to a gesture may")
        }
        XCTAssertTrue(page.isClosed)
        XCTAssertEqual(page.performed, [])
    }
}
