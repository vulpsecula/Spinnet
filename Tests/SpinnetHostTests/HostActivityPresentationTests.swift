import AppKit
import SpinnetCore
import SpinnetPluginTestKit
import SpinnetReviewedTools
import XCTest
import SpinnetTestSupport
import SpinnetWindowing
@testable import SpinnetHost

final class HostActivityPresentationTests: XCTestCase {
    func testEndedTasksRemainReachableWithStatusItemPreferenceOffUntilCleared() throws {
        _ = NSApplication.shared
        let activities = HostActivities(), owner = PluginID("task-owner")
        let controller = StatusItemController(openSettings: {}, quit: {}, activities: activities)
        controller.install()
        defer { controller.setShowsStatusItem(true) }
        controller.setShowsStatusItem(false)
        let statusItem = try XCTUnwrap(controller.statusItem)
        XCTAssertFalse(statusItem.isVisible)

        let first = try activities.register(owner: owner, pluginName: "Packages", kind: .task(.sample()), stop: {})
        let second = try activities.register(owner: owner, pluginName: "Packages", kind: .task(.sample()), stop: {})
        activities.updateTask(first.id, .sample("Upgrade", .ended(.completed)))
        activities.updateTask(second.id, .sample("Remove", .ended(.completed)))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(statusItem.isVisible, "Retained Tasks must remain reachable")

        let menu = try XCTUnwrap(statusItem.menu)
        controller.menuWillOpen(menu)
        let taskItem = try XCTUnwrap(menu.items.first { $0.title == "Packages: Upgrade" })
        NSApp.sendAction(try XCTUnwrap(taskItem.action), to: taskItem.target, from: taskItem)
        let window = try XCTUnwrap(NSApp.windows.first { $0.title == "Packages — Upgrade" && $0.isVisible })
        defer { window.close() }

        let clear = try XCTUnwrap(window.contentView?.subviews.compactMap { $0 as? HostCapsuleButton }
            .first { $0.title == "Clear" })
        clear.performClick(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(statusItem.isVisible, "The remaining ended Task keeps the Status Item reachable")
        XCTAssertEqual(activities.list().map(\.id), [second.id])

        let clearAll = try XCTUnwrap(menu.items.first { $0.title == "Clear Ended Tasks" })
        NSApp.sendAction(try XCTUnwrap(clearAll.action), to: clearAll.target, from: clearAll)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(statusItem.isVisible, "An open menu is never pulled away")
        controller.menuDidClose(menu)
        XCTAssertFalse(statusItem.isVisible, "The Status Item hides after the last Activity is cleared")
        XCTAssertTrue(activities.list().isEmpty)
    }

    func testStatusMenuKeepsEndedTasksOpenableAndLetsTheUserClearThem() throws {
        _ = NSApplication.shared
        let activities = HostActivities(), owner = PluginID("task-owner")
        let task = try activities.register(owner: owner, pluginName: "Packages", kind: .task(.sample()), stop: {})
        let controller = StatusItemController(openSettings: {}, quit: {}, activities: activities)
        activities.updateTask(task.id, .sample())
        let running = controller.makeMenu()
        XCTAssertNotNil(running.items.first { $0.title == "Packages: Upgrade" }?.action)
        let runningRow = try XCTUnwrap(running.items.first { $0.title == "Packages: Upgrade" }?.view as? HostActivityMenuRow)
        let stop = try XCTUnwrap(runningRow.subviews.compactMap { $0 as? HostCapsuleButton }.first)
        XCTAssertEqual(stop.title, "Stop")
        XCTAssertEqual(stop.accessibilityLabel(), "Stop Packages — Upgrade")
        XCTAssertEqual(stop.intrinsicContentSize.height, 20)
        XCTAssertTrue(stop.isEnabled)
        activities.updateTask(task.id, .sample("Upgrade", .ended(.completed)))
        XCTAssertEqual(activities.list(for: owner).count, 1, "Keep task history available to the Plugin")
        let menu = controller.makeMenu()
        XCTAssertNotNil(menu.items.first { $0.title == "Packages: Upgrade" }?.action)
        let endedRow = try XCTUnwrap(menu.items.first { $0.title == "Packages: Upgrade" }?.view as? HostActivityMenuRow)
        XCTAssertEqual(endedRow.displayedStatus, "Ended: completed")
        let clear = try XCTUnwrap(menu.items.first { $0.title == "Clear Ended Tasks" })
        NSApp.sendAction(try XCTUnwrap(clear.action), to: clear.target, from: clear)
        XCTAssertTrue(activities.list().isEmpty)
        let recovery = try activities.register(owner: owner, pluginName: "Packages", kind: .unaccountedWork(HostText("unknown")), stop: {})
        XCTAssertTrue(controller.makeMenu().items.contains { $0.representedObject as? String == recovery.id }, "Keep unresolved resource supervision visible")
    }

    func testOpeningATaskFromTheStatusMenuReusesItsWindowWithoutStoppingIt() throws {
        _ = NSApplication.shared
        let activities = HostActivities(), owner = PluginID("task-owner")
        var stops = 0
        let task = try activities.register(owner: owner, pluginName: "Packages", kind: .task(.sample()),
                                           removesOnStop: false, stop: { stops += 1 })
        activities.updateTask(task.id, .sample())
        let controller = StatusItemController(openSettings: {}, quit: {}, activities: activities)
        let item = try XCTUnwrap(controller.makeMenu().items.first { $0.title == "Packages: Upgrade" })
        let action = try XCTUnwrap(item.action)
        NSApp.sendAction(action, to: item.target, from: item)
        let window = try XCTUnwrap(NSApp.windows.first { $0.title == "Packages — Upgrade" && $0.isVisible })
        defer { window.close() }
        NSApp.sendAction(action, to: item.target, from: item)
        XCTAssertEqual(NSApp.windows.filter { $0.title == "Packages — Upgrade" && $0.isVisible }.count, 1)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(stops, 0)
    }

    func testTaskWindowShowsSelectableOutputAndUpdatesWhileRunning() throws {
        _ = NSApplication.shared
        let activities = HostActivities(), owner = PluginID("task-owner")
        let task = try activities.register(owner: owner, pluginName: "Packages", kind: .task(.sample()), stop: {})
        func detail(_ stage: String, _ output: String) -> HostTask {
            var task = HostTask.sample("Upgrade", stage: stage, output: output)
            task.log = ["latest log"]
            return task
        }
        activities.updateTask(task.id, detail("fetching", "first output"))
        let controller = StatusItemController(openSettings: {}, quit: {}, activities: activities)
        let item = try XCTUnwrap(controller.makeMenu().items.first { $0.title == "Packages: Upgrade" })
        NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item)
        let window = try XCTUnwrap(NSApp.windows.first { $0.title == "Packages — Upgrade" && $0.isVisible })
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        let outputViews = descendants(try XCTUnwrap(window.contentView)).compactMap { $0 as? NSTextView }
        XCTAssertEqual(outputViews.count, 1, "The Task has one output region even when a log is present")
        let output = try XCTUnwrap(outputViews.first)
        XCTAssertTrue(output.isSelectable)
        XCTAssertFalse(output.isEditable)
        XCTAssertEqual(output.string, "first output")
        XCTAssertEqual(window.accessibilityLabel(), "Task details for Packages — Upgrade")
        XCTAssertEqual(output.accessibilityLabel(), "Command output")
        activities.updateTask(task.id, detail("installing", "new output"))
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(output.string, "new output")
        activities.updateTask(task.id, detail("finishing", ""))
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(output.string, "latest log")
    }

    func testTaskWindowShowsRecoveredLegacyLogWhenOutputIsMissing() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let id = "activity_legacy_log", directory = root.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let ended = Date().timeIntervalSinceReferenceDate
        let journal: [String: Any] = [
            "id": id, "owner": "brew", "pluginName": "Homebrew",
            "input": ["tool": "homebrew", "operation": "cleanup"], "package": [:],
            "executable": "/opt/homebrew/bin/brew", "started": ended, "ended": ended,
            "detached": false, "stage": "finished", "log": ["First legacy line", "Second legacy line"],
            "result": ["outcome": "completed"]
        ]
        try JSONSerialization.data(withJSONObject: journal).write(to: directory.appendingPathComponent("task.json"))

        let activities = HostActivities(retention: .never)
        let host = HostReviewedToolTasks(activities: activities, journal: root,
                                         runnerURL: URL(fileURLWithPath: "/missing"))
        let activity = try XCTUnwrap(activities.list().first { $0.id == id })
        let controller = StatusItemController(openSettings: {}, quit: {}, activities: activities)
        let item = try XCTUnwrap(controller.makeMenu().items.first { $0.representedObject as? String == id && $0.action != nil })
        NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item)
        let window = try XCTUnwrap(NSApp.windows.first { $0.title == activity.localizedName && $0.isVisible })
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        let outputs = descendants(try XCTUnwrap(window.contentView)).compactMap { $0 as? NSTextView }
        XCTAssertEqual(outputs.count, 1)
        let output = try XCTUnwrap(outputs.first)
        XCTAssertEqual(output.string, "First legacy line\nSecond legacy line")
        XCTAssertTrue(output.isSelectable)
        XCTAssertFalse(output.isEditable)
        withExtendedLifetime(host) {}
    }

    func testTaskWindowStopUsesTheHostActivityStopControl() throws {
        _ = NSApplication.shared
        let activities = HostActivities(), owner = PluginID("task-owner")
        var stops = 0
        let task = try activities.register(owner: owner, pluginName: "Packages", kind: .task(.sample()),
                                           removesOnStop: false, stop: { stops += 1 })
        activities.updateTask(task.id, .sample())
        let controller = StatusItemController(openSettings: {}, quit: {}, activities: activities)
        let item = try XCTUnwrap(controller.makeMenu().items.first { $0.title == "Packages: Upgrade" })
        NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item)
        let window = try XCTUnwrap(NSApp.windows.first { $0.title == "Packages — Upgrade" && $0.isVisible })
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        func children(_ object: NSObject) -> [NSObject] {
            let selector = NSSelectorFromString("accessibilityChildren")
            let accessible = object.responds(to: selector)
                ? object.perform(selector)?.takeUnretainedValue() as? [NSObject] ?? [] : []
            return accessible + ((object as? NSView)?.subviews ?? [])
        }
        func stopButton(_ object: NSObject, visited: inout Set<ObjectIdentifier>) -> (any NSAccessibilityButton)? {
            guard visited.insert(ObjectIdentifier(object)).inserted else { return nil }
            let label = NSSelectorFromString("accessibilityLabel")
            if object.responds(to: label), object.perform(label)?.takeUnretainedValue() as? String == "Stop Packages — Upgrade",
               let button = object as? any NSAccessibilityButton { return button }
            for child in children(object) { if let button = stopButton(child, visited: &visited) { return button } }
            return nil
        }
        var visited = Set<ObjectIdentifier>()
        let button = try XCTUnwrap(stopButton(try XCTUnwrap(window.contentView), visited: &visited))
        _ = button.accessibilityPerformPress()
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(activities.list().map(\.id), [task.id], "Stopping a Task waits for its actual completion")
    }

    func testTaskWindowRemainsOpenAfterEndingAndClosesWhenCleared() throws {
        _ = NSApplication.shared
        let activities = HostActivities(), owner = PluginID("task-owner")
        let task = try activities.register(owner: owner, pluginName: "Packages", kind: .task(.sample()), stop: {})
        activities.updateTask(task.id, .sample())
        let controller = StatusItemController(openSettings: {}, quit: {}, activities: activities)
        let item = try XCTUnwrap(controller.makeMenu().items.first { $0.title == "Packages: Upgrade" })
        NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item)
        let window = try XCTUnwrap(NSApp.windows.first { $0.title == "Packages — Upgrade" && $0.isVisible })
        defer { window.close() }
        activities.updateTask(task.id, .sample("Upgrade", .ended(.completed)))
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertTrue(window.isVisible)
        let menu = controller.makeMenu()
        let ended = try XCTUnwrap(menu.items.first { $0.title == "Packages: Upgrade" })
        NSApp.sendAction(try XCTUnwrap(ended.action), to: ended.target, from: ended)
        XCTAssertTrue(window.isVisible)
        let clear = try XCTUnwrap(menu.items.first { $0.title == "Clear Ended Tasks" })
        NSApp.sendAction(try XCTUnwrap(clear.action), to: clear.target, from: clear)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertFalse(window.isVisible)
    }

    func testVisibleRowsRefreshWithTheActualRunLoopTimerAndPauseWhenHidden() throws {
        try XCTSkipIf(SlowTests.skipped, SlowTests.reason)
        let recorded = RecordedKeepAwake()
        let owner = PluginID("clock")
        try recorded.effects.start(KeepAwakeRequest(mode: .duration(60)), owner: owner, pluginName: "Clock")
        let model = HostActivityListModel(activities: recorded.activities, owner: owner)
        model.setAvailable(true)
        model.setVisible(true)
        recorded.advance(by: 1)
        let visibleTick = expectation(description: "Actual run-loop timer refreshes the visible control")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { visibleTick.fulfill() }
        wait(for: [visibleTick], timeout: 2)
        XCTAssertEqual(model.rows.first?.status, "59s remaining")
        model.setVisible(false)
        recorded.advance(by: 1)
        let hiddenTick = expectation(description: "A hidden control stays unchanged across a timer interval")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { hiddenTick.fulfill() }
        wait(for: [hiddenTick], timeout: 2)
        XCTAssertEqual(model.rows.first?.status, "59s remaining")
    }

    func testVisibleOwnControlCountsSecondsAndStopsWithoutCallingPlugin() throws {
        let recorded = RecordedKeepAwake()
        let owner = PluginID("own"), other = PluginID("other")
        let own = try recorded.effects.start(KeepAwakeRequest(mode: .duration(60)), owner: owner, pluginName: "Own")
        let foreign = try recorded.effects.start(KeepAwakeRequest(), owner: other, pluginName: "Other")
        var tick: (() -> Void)?, schedules = 0, cancellations = 0
        let model = HostActivityListModel(activities: recorded.activities, owner: owner, scheduleTick: {
            tick = $0; schedules += 1; return { cancellations += 1 }
        })
        model.setAvailable(true)
        XCTAssertEqual(schedules, 0)
        model.setVisible(true)
        XCTAssertEqual(model.rows.map(\.id), [own.id])
        XCTAssertEqual(schedules, 1)
        recorded.advance(by: 1); tick?()
        XCTAssertEqual(model.rows.first?.status, "59s remaining")
        model.stop(foreign.id)
        XCTAssertEqual(recorded.activities.list(for: other).count, 1)
        model.setVisible(false)
        XCTAssertEqual(cancellations, 1)
        recorded.advance(by: 1); tick?()
        XCTAssertEqual(model.rows.first?.status, "59s remaining")
        model.setVisible(true)
        XCTAssertEqual(model.rows.first?.status, "58s remaining")
        model.stop(own.id)
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertEqual(cancellations, 2)
        XCTAssertEqual(recorded.power.count, 2, "The other Plugin's effect remains")
        recorded.effects.shutdown()
    }

    func testOpenStatusItemRefreshesSecondsInPlaceAndStopsItsTimerWhenClosed() throws {
        _ = NSApplication.shared
        let recorded = RecordedKeepAwake()
        try recorded.effects.start(KeepAwakeRequest(mode: .duration(60)), owner: PluginID("clock"), pluginName: "Clock")
        var tick: (() -> Void)?, cancellations = 0
        let controller = StatusItemController(openSettings: {}, quit: {}, activities: recorded.activities, scheduleTick: {
            tick = $0; return { cancellations += 1 }
        })
        let menu = controller.makeMenu()
        XCTAssertNil(tick, "A closed menu has no timer")
        controller.menuWillOpen(menu)
        let row = try XCTUnwrap(menu.items.compactMap { $0.view as? HostActivityMenuRow }.first)
        let stop = try XCTUnwrap(row.subviews.compactMap { $0 as? HostCapsuleButton }.first)
        let before = row.displayedStatus
        recorded.advance(by: 1); tick?()
        let after = row.displayedStatus
        XCTAssertNotEqual(after, before)
        XCTAssertTrue(row.subviews.contains { $0 === stop }, "Tick keeps the Stop control in place")
        controller.menuDidClose(menu)
        XCTAssertEqual(cancellations, 1)
        recorded.advance(by: 1); tick?()
        XCTAssertEqual(row.displayedStatus, after)
    }

    private func openPinnedActivityPanel(_ recorded: RecordedKeepAwake) throws -> (PageHarness, PluginViewPanelWindow, PluginPageModel) {
        _ = NSApplication.shared
        try recorded.effects.start(KeepAwakeRequest(mode: .duration(60)), owner: PageHarness.pluginID, pluginName: "Clock")
        var window: PluginViewPanelWindow?
        let harness = try PageHarness(activities: recorded.activities, makePageWindow: { model in
            let native = PluginViewPanelWindow(pageModel: model); window = native; return native
        })
        try harness.open(.object(["id": .string("activities"), "title": .string("Activity visibility probe"), "content": .array([
            .object(["kind": .string("activity_list"), "id": .string("held")])])]))
        let panel = try XCTUnwrap(window)
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        // Losing focus during a timer interval closes an unpinned panel.
        model.isPinned = true
        return (harness, panel, model)
    }

    func testPinnedActivityPanelResumesAfterLosingFocusWhileHidden() throws {
        let recorded = RecordedKeepAwake()
        let (harness, panel, model) = try openPinnedActivityPanel(recorded)
        defer { panel.close(); recorded.effects.shutdown() }
        let visibility = try XCTUnwrap(panel.onSourceVisibility)
        visibility(true)
        XCTAssertEqual(model.activityList.rows.first?.status, "1m 00s remaining")
        visibility(false)
        panel.onResignKey?()
        recorded.advance(by: 2)
        XCTAssertTrue(harness.windows.pageModel(for: PageHarness.pluginID) === model)
        XCTAssertEqual(model.activityList.rows.first?.status, "1m 00s remaining")
        visibility(true)
        XCTAssertEqual(model.activityList.rows.first?.status, "58s remaining")

        model.isPinned = false
        panel.onResignKey?()
        XCTAssertNil(harness.windows.pageModel(for: PageHarness.pluginID))
    }

    func testActualPanelWorkspaceVisibilityPausesNativeActivityUpdatesAndCloseLeavesEffectHeld() throws {
        try XCTSkipIf(SlowTests.skipped, SlowTests.reason)
        _ = NSApplication.shared
        let oldPolicy = NSApplication.shared.activationPolicy()
        _ = HostScreenPresence.setActivationPolicy(.accessory)
        defer { _ = HostScreenPresence.setActivationPolicy(oldPolicy) }
        NSApplication.shared.finishLaunching()
        let recorded = RecordedKeepAwake()
        let (harness, panel, model) = try openPinnedActivityPanel(recorded)
        defer { panel.close(); recorded.effects.shutdown() }
        // Let WindowServer deliver ordering and occlusion notifications
        // before deciding whether a visible-desktop check is available.
        let deadline = Date().addingTimeInterval(0.2)
        while let event = NSApplication.shared.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
            NSApplication.shared.sendEvent(event)
            if Date() >= deadline { break }
        }
        guard panel.sourceIsVisible else {
            throw XCTSkip("WindowServer did not report the test panel visible; live desktop acceptance remains required")
        }
        XCTAssertEqual(model.activityList.rows.first?.status, "1m 00s remaining")
        recorded.advance(by: 1)
        let visibleTick = expectation(description: "The visible panel updates using its actual one-second timer")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { visibleTick.fulfill() }
        wait(for: [visibleTick], timeout: 2)
        XCTAssertEqual(model.activityList.rows.first?.status, "59s remaining")
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        XCTAssertFalse(panel.sourceIsVisible)
        let hiddenRows = model.activityList.rows
        recorded.advance(by: 1)
        let waited = expectation(description: "Allow an actual one-second timer opportunity")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { waited.fulfill() }
        wait(for: [waited], timeout: 2)
        XCTAssertEqual(model.activityList.rows, hiddenRows)
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        XCTAssertTrue(harness.windows.pageModel(for: PageHarness.pluginID) === model)
        XCTAssertTrue(panel.sourceIsVisible)
        XCTAssertEqual(model.activityList.rows.first?.status, "58s remaining")
        panel.close()
        XCTAssertEqual(recorded.power.count, 2, "Closing the actual panel does not stop its Effect")
    }
}
