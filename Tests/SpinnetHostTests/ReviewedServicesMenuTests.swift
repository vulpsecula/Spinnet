import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class ReviewedServicesMenuTests: XCTestCase {
    func testServicesPanelUsesNonactivatingNativeWindowPolicy() throws {
        _ = NSApplication.shared
        let model = ReviewedServicesSurface(authorizeRead: {}, read: { _ in .object(["services": .array([])]) }, authorizeControl: { _, _ in }, control: { _, _, _ in XCTFail("Showing cannot mutate") }, background: { $0() }, executor: { $0() }, schedule: { _, _ in })
        let controller = ReviewedServicesWindowController()
        controller.show(model, owner: PluginID("external.services"))
        defer { controller.close() }
        let panel = try XCTUnwrap(NSApplication.shared.windows.first { $0.title == "Homebrew Services" })
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
    }
    func testNativeStatusMenuReadsOnlyWhileExpandedAndControlsCurrentOwner() throws {
        _ = NSApplication.shared
        var reads = 0, operations: [String] = [], timers: [() -> Void] = []
        let surface = ReviewedServicesSurface(authorizeRead: {}, read: { _ in
            reads += 1
            return .object(["services": .array([.object(["name": .string("redis"), "status": .string("started"), "user_owned": .bool(true)]), .object(["name": .string("postgresql@16"), "status": .string("started"), "user_owned": .bool(false)])])])
        }, authorizeControl: { _, _ in }, control: { operation, _, done in operations.append(operation); done("Confirmation declined") }, background: { $0() }, executor: { $0() }, schedule: { _, task in timers.append(task) })
        let controller = StatusItemController(openSettings: {}, quit: {})
        let owner = PluginID("external.services")
        controller.showServices(surface, owner: owner)
        let menu = controller.makeMenu()
        assertFollowsTheIconRule(menu)
        let services = try XCTUnwrap(menu.items.first { $0.title == "Homebrew Services" }?.submenu)
        XCTAssertEqual(reads, 0, "Registering a menu cannot start background collection")
        services.delegate?.menuWillOpen?(services)
        XCTAssertEqual(reads, 1)
        let redis = try XCTUnwrap(services.items.firstIndex { $0.title == "redis" })
        XCTAssertNil(services.items[redis].submenu, "No third level")
        let row = try XCTUnwrap(services.items[redis].view as? HostMenuRow)
        XCTAssertEqual(row.content.news, "Running")
        XCTAssertEqual(row.button?.title, "Stop")
        let foreign = try XCTUnwrap(services.items.first { $0.title == "postgresql@16" })
        XCTAssertFalse(foreign.isEnabled)
        XCTAssertNil((foreign.view as? HostMenuRow)?.button, "The system's services cannot be stopped here")
        let stop = try XCTUnwrap(services.items[redis] as? HostMenuItem)
        services.delegate?.menuDidClose?(services)
        _ = stop.target?.perform(stop.action)
        XCTAssertEqual(operations, ["serviceStop"])
        drainMainQueue()
        timers.forEach { $0() }
        XCTAssertEqual(reads, 1, "Closed menus stop polling")
        controller.invalidateServices(owner)
        XCTAssertFalse(controller.makeMenu().items.contains { $0.title == "Homebrew Services" })
        _ = stop.target?.perform(stop.action)
        XCTAssertEqual(operations, ["serviceStop"], "Removed owners cannot reuse old controls")
    }
    func testNoServicesIsSaidInTheRowAndReadAgainWhenTheMenuOpens() throws {
        _ = NSApplication.shared
        var names: [String] = []
        let surface = ReviewedServicesSurface(authorizeRead: {}, read: { _ in
            .object(["services": .array(names.map { .object(["name": .string($0), "status": .string("none"), "user_owned": .bool(true)]) })])
        }, authorizeControl: { _, _ in }, control: { _, _, _ in }, background: { $0() }, executor: { $0() }, schedule: { _, _ in })
        let controller = StatusItemController(openSettings: {}, quit: {})
        controller.showServices(surface, owner: PluginID("external.services"))
        let menu = controller.makeMenu()
        let item = try XCTUnwrap(menu.items.first { $0.title == "Homebrew Services" })
        let services = try XCTUnwrap(item.submenu)
        services.delegate?.menuWillOpen?(services)
        services.delegate?.menuDidClose?(services)
        XCTAssertFalse(item.isEnabled)
        XCTAssertNil(item.submenu)
        XCTAssertEqual(item.accessibilityLabel(), "Homebrew Services, None")
        names = ["redis"]
        drainMainQueue()
        menu.delegate?.menuWillOpen?(menu)
        let again = try XCTUnwrap(menu.items.first { $0.title.hasPrefix("Homebrew Services") })
        XCTAssertTrue(again.isEnabled)
        XCTAssertEqual(again.submenu?.items.map(\.title), ["redis"])
    }

    func testClosingAndReopeningBeforeTheDeferredCloseKeepsPolling() throws {
        _ = NSApplication.shared
        var reads = 0, timers: [() -> Void] = []
        let surface = ReviewedServicesSurface(authorizeRead: {}, read: { _ in
            reads += 1
            return .object(["services": .array([])])
        }, authorizeControl: { _, _ in }, control: { _, _, _ in XCTFail("Polling cannot mutate") },
           background: { $0() }, executor: { $0() }, schedule: { _, task in timers.append(task) })
        let controller = StatusItemController(openSettings: {}, quit: {})
        controller.showServices(surface, owner: PluginID("external.services"))
        let menu = controller.makeMenu()
        let services = try XCTUnwrap(menu.items.first { $0.title == "Homebrew Services" }?.submenu)
        services.delegate?.menuWillOpen?(services)
        services.delegate?.menuDidClose?(services)
        menu.delegate?.menuWillOpen?(menu)
        drainMainQueue()
        XCTAssertEqual(reads, 1)
        try XCTUnwrap(timers.first)()
        XCTAssertEqual(reads, 2)
    }

    func testEachServiceInTheWindowHasItsOwnControls() throws {
        _ = NSApplication.shared
        var answer: [(String, String, Bool)] = [("mysql", "started", true), ("redis", "none", true), ("unbound", "started", false)]
        var operations: [String] = [], outcome: String?, fails = false
        let model = ReviewedServicesSurface(authorizeRead: {}, read: { _ in
            if fails { throw PluginHostServiceError.failed("Homebrew timed out.") }
            return .object(["services": .array(answer.map { .object(["name": .string($0.0), "status": .string($0.1), "user_owned": .bool($0.2)]) })])
        }, authorizeControl: { _, _ in }, control: { operation, name, done in operations.append("\(operation) \(name)"); done(outcome) },
           background: { $0() }, executor: { $0() }, schedule: { _, _ in })
        let view = ReviewedServicesView()
        model.onChange = { view.update(model) }
        model.setVisible(true)
        XCTAssertEqual(view.rows.map { $0.buttons.map(\.title) }, [["Restart", "Stop"], ["Start"], []])
        XCTAssertEqual(view.rows[0].buttons[1].accessibleName, "Stop mysql")
        let first = view.rows[0]
        model.refresh()
        XCTAssertTrue(view.rows[0] === first)
        view.rows[0].buttons[1].performClick(nil)
        XCTAssertEqual(operations, ["serviceStop mysql"])
        XCTAssertNil(model.problem)
        answer[0].1 = "none"
        model.refresh()
        XCTAssertEqual(view.rows[0].buttons.map(\.title), ["Start"])
        outcome = "Another Homebrew Task is running or waiting for confirmation."
        view.rows[0].buttons[0].performClick(nil)
        XCTAssertEqual(model.problem, outcome)
        XCTAssertNil(model.readProblem, "Nothing to read again")
        fails = true
        model.refresh()
        XCTAssertTrue(view.rows.isEmpty)
        XCTAssertNotNil(model.readProblem)
    }
}
