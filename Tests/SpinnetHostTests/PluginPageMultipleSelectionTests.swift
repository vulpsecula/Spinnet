import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class PluginPageMultipleSelectionTests: XCTestCase {
    private var harness: PageHarness!

    override func setUp() {
        harness = try! PageHarness()
    }

    private var model: PluginPageModel { harness.windows.pageModel(for: PageHarness.pluginID)! }

    private static func page(_ ids: [String] = ["a", "b", "c", "d", "e"], selection: String? = "multiple",
                             defaultIsSingle: Bool = false, pinned: Set<String> = []) -> JSONValue {
        var open: [String: JSONValue] = ["id": .string("open"), "title": .string("Open"), "default": .bool(true)]
        if defaultIsSingle { open["single"] = .bool(true) }
        var actions: [JSONValue] = [.object(open),
            .object(["id": .string("pin"), "title": .string("Pin"), "toggle": .string("pinned")]),
            .object(["id": .string("copy"), "title": .string("Copy"), "perform": .string("clipboard.write")])]
        if selection == "multiple" {
            actions.insert(.object(["id": .string("rename"), "title": .string("Rename"), "single": .bool(true)]), at: 1)
        }
        var list: [String: JSONValue] = [
            "kind": .string("list"), "id": .string("results"), "actions": .array(actions),
            "items": .array(ids.map { id in
                var item: [String: JSONValue] = ["id": .string(id), "title": .string("Item \(id)"), "text": .string(id.uppercased())]
                if pinned.contains(id) { item["marks"] = .array([.string("pinned")]) }
                return .object(item)
            })
        ]
        if let selection { list["selection"] = .string(selection) }
        return PageHarness.page("clips", [.object(list)])
    }

    private func position(_ id: String) -> Int { model.window?.position(of: id) ?? -1 }

    func testSelectingFocusesTheCollectionAndSendsNothing() throws {
        try harness.open(Self.page())
        XCTAssertTrue(model.selectsMultiple)
        model.click("c", modifier: .command)
        model.click("e", modifier: .shift)
        XCTAssertEqual(model.selectedItems, ["c", "d", "e"])
        XCTAssertTrue(model.isSelected(position("d")))
        XCTAssertFalse(model.isSelected(position("b")))
        XCTAssertEqual(model.selectionAccessibilityValue, "3 items selected")
        XCTAssertTrue(model.extendSelection(.up))
        XCTAssertTrue(model.selectAll())
        XCTAssertEqual(model.selectedItems, ["a", "b", "c", "d", "e"])
        XCTAssertEqual(model.focused, "results")
        XCTAssertTrue(harness.events.isEmpty, "Selecting sends nothing")

        harness = try PageHarness()
        try harness.open(Self.page(selection: nil))
        XCTAssertFalse(model.selectAll(), "A single Collection has no ⌘A")
        XCTAssertNil(model.selectionAccessibilityValue)
    }

    func testOneItemActionCarriesTheWholeSelection() throws {
        try harness.open(Self.page())
        model.click("b")
        model.click("d", modifier: .command)
        model.returnPressedInCollection()
        guard case .itemAction("clips", "results", "open", let item, _, let items?)? = harness.events.last?.event else {
            return XCTFail("No group item action: \(harness.events.map(\.event))")
        }
        XCTAssertEqual(item.id, "d", "Return starts on the focused item")
        XCTAssertEqual(items.map(\.id), ["b", "d"])
        try harness.answer(nil)

        model.click(at: position("b"))
        model.doubleClick(at: position("b"))
        guard case .itemAction(_, _, "open", let clicked, _, let again?)? = harness.events.last?.event else {
            return XCTFail("No double-click")
        }
        XCTAssertEqual(clicked.id, "b")
        XCTAssertEqual(again.map(\.id), ["b", "d"])
        XCTAssertEqual(model.selectedItems, ["b", "d"])
        try harness.answer(nil)

        model.rightClick(at: position("d"))
        XCTAssertEqual(model.selectedItems, ["b", "d"], "A right click within the selection keeps it")
        let pin = try XCTUnwrap(model.contextMenu(at: position("d")).first { $0.action.id == "pin" })
        model.choose(pin.action, at: position("d"))
        guard case .itemAction(_, _, "pin", let menuItem, _, let pinned?)? = harness.events.last?.event else {
            return XCTFail("No context menu action")
        }
        XCTAssertEqual(menuItem.id, "d")
        XCTAssertEqual(pinned.map(\.id), ["b", "d"])
    }

    func testCopyJoinsTheSelectedTextsByNewlines() throws {
        try harness.open(Self.page())
        model.click("d", modifier: .command)
        model.click("b", modifier: .command)
        XCTAssertTrue(model.copySelection())
        let copy = try XCTUnwrap(harness.performer.performed.last?.operation)
        XCTAssertEqual(copy.perform, "clipboard.write")
        XCTAssertEqual(copy.input, .object(["text": .string("A\nB\nD")]))
    }
}
