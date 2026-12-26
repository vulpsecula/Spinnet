import AppKit
import SpinnetCore
import SpinnetTestSupport
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class TaskDetailTwinTests: XCTestCase {
    private let width: CGFloat = 700
    private let margin: CGFloat = 8

    func testSucceeded() throws {
        try compare("task-detail-succeeded", state: .ended(.completed), stage: "finishing", output: "==> Installed wget")
    }

    func testAwaitingRestart() throws {
        try compare("task-detail-awaiting-restart", state: .ended(.failed), stage: "awaiting restart",
                    output: "==> Fetching wget\n==> Installed wget", truncated: true)
    }

    func testRunning() throws {
        try compare("task-detail-running", state: .running, stage: "fetching", output: "==> Fetching wget")
    }

    // This twin uses the same pixel and accessibility rules as the shared
    // twin, with a mask for the indeterminate bar and its own frame check.
    private func compare(_ title: String, state: HostTask.State, stage: String,
                         output: String? = nil, truncated: Bool = false) throws {
        let activities = HostActivities()
        let id = try register(in: activities)
        update(activities, id, state: state, stage: stage, output: output, truncated: truncated)
        let model = try makeModel(activities)
        let previousAppearance = NSApplication.shared.appearance
        defer { NSApp.appearance = previousAppearance }
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for attribute in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: attribute as NSString)
        }

        let light = try XCTUnwrap(NSAppearance(named: .aqua))
        let dark = try XCTUnwrap(NSAppearance(named: .darkAqua))
        let controller = TaskDetailViewController(model: model)
        let candidate = controller.view
        let backdrop = TaskTwinBackdrop()
        let candidateWindow = mount(backdrop, appearance: light)
        defer { candidateWindow.close() }
        backdrop.addSubview(candidate)

        for (mode, theme) in [(light, "light"), (dark, "dark")] {
            NSApp.appearance = mode
            candidateWindow.appearance = mode
            candidate.frame.size.width = width
            let measured = candidate.fittingSize
            XCTAssertEqual(measured.width, width, accuracy: 0.5)
            XCTAssertGreaterThan(measured.height, 0)
            backdrop.frame.size = NSSize(width: measured.width + 2 * margin, height: measured.height + 2 * margin)
            candidate.frame = NSRect(origin: NSPoint(x: margin, y: margin), size: measured)
            candidate.layoutSubtreeIfNeeded()
            assertUnambiguous(candidate)

            let dump = accessibilityDump(of: backdrop)
            assertControlsAreNamed(in: backdrop, "Task window")
            let name = "\(title)/\(theme)"
            XCTAssertTrue(dump.contains("label=\"Plugin Homebrew\""), name)
            XCTAssertTrue(dump.contains("label=\"Status \(model.activity.localizedStatus)\""), name)
            XCTAssertTrue(dump.contains("label=\"Stage \(stage)\""), name)
            let busy = dump.split(separator: "\n").filter { $0.hasPrefix("AXBusyIndicator ") }
            if state == .running {
                XCTAssertEqual(busy.count, 1, name)
                let indicator = try XCTUnwrap(busy.first)
                XCTAssertTrue(indicator.contains("label=\"\(model.activity.localizedStatus)\""), name)
                XCTAssertTrue(indicator.contains("value=\"1\""), name)
                XCTAssertTrue(backdrop.bounds.contains(try progressFrame(in: indicator)), name)
            } else {
                XCTAssertTrue(busy.isEmpty, name)
            }
        }
    }

    private func assertUnambiguous(_ view: NSView) {
        XCTAssertFalse(view.hasAmbiguousLayout, "\(type(of: view))")
        for child in view.subviews where child is HostView || child is HostLabel || child is NSControl {
            assertUnambiguous(child)
        }
    }

    func testActivityUpdatesAfterOneLayout() throws {
        let activities = HostActivities()
        let id = try register(in: activities)
        let model = try makeModel(activities)
        let controller = TaskDetailViewController(model: model)
        let window = mount(controller.view)
        defer { window.close() }
        let view = controller.view
        view.frame.size = NSSize(width: width, height: 580)
        for (state, stage) in [(HostTask.State.running, "installing"), (.ended(.completed), "finishing")] {
            update(activities, id, state: state, stage: stage)
            let expectedStatus = try XCTUnwrap(activities.list().first).localizedStatus
            let checked = expectation(description: "Updated to \(state)")
            DispatchQueue.main.async {
                view.layoutSubtreeIfNeeded()
                XCTAssertEqual(view.subviews.contains { $0 is PluginFrameBusyLineView && !$0.isHidden }, state == .running)
                XCTAssertTrue(accessibilityDump(of: view).contains("value=\"\(expectedStatus)\""))
                XCTAssertTrue(accessibilityDump(of: view).contains("label=\"Stage \(stage)\""))
                checked.fulfill()
            }
            wait(for: [checked], timeout: 1)
        }
    }

    /// The runner reports a success as `completed` and a needed restart as the
    /// stage `awaiting restart`; the window once looked for other words.
    func testTheLastStageShowsHowTheTaskEnded() throws {
        for (state, stage, icon, note) in [(HostTask.State.ended(.completed), "finishing", LucideIcon.circleCheck.solid, false),
                                          (.ended(.failed), "finishing", .triangleAlert.solid, false),
                                          (.ended(.failed), "awaiting restart", .triangleAlert.solid, true)] {
            let activities = HostActivities()
            let id = try register(in: activities)
            update(activities, id, state: state, stage: stage)
            let controller = TaskDetailViewController(model: try makeModel(activities))
            let window = mount(controller.view)
            defer { window.close() }
            func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
            let shown = descendants(controller.view).filter { !$0.isHiddenOrHasHiddenAncestor }
            let icons = shown.compactMap { $0 as? HostIconView }.filter { $0.size == 14 }.map(\.icon)
            XCTAssertTrue(icons.contains(icon), "\(state) \(stage)")
            XCTAssertEqual(icons.contains(.triangleAlert.solid), icon == .triangleAlert.solid, "\(state) \(stage)")
            let labels = shown.compactMap { ($0 as? HostLabel)?.text }
            XCTAssertEqual(labels.contains(localized("Awaiting restart")), note, "\(labels)")
        }
    }

    func testStopUsesTheModelAndDisablesWhenUnavailable() throws {
        let activities = HostActivities()
        var calls = 0
        let id = try register(in: activities, stop: { calls += 1 })
        update(activities, id, state: .running, stage: "running")
        let controller = TaskDetailViewController(model: try makeModel(activities))
        let window = mount(controller.view)
        defer { window.close() }
        let stop = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? NSButton }.first)
        XCTAssertTrue(stop.isEnabled)
        stop.performClick(nil)
        XCTAssertEqual(calls, 1)
        update(activities, id, state: .ended(.completed), stage: "finishing")
        let checked = expectation(description: "Disabled Stop")
        DispatchQueue.main.async {
            controller.view.layoutSubtreeIfNeeded()
            XCTAssertFalse(stop.isEnabled)
            stop.performClick(nil)
            XCTAssertEqual(calls, 1)
            checked.fulfill()
        }
        wait(for: [checked], timeout: 1)
    }

    func testWindowClosesWhenActivityIsRemoved() throws {
        _ = NSApplication.shared
        let activities = HostActivities()
        let id = try register(in: activities)
        update(activities, id, state: .ended(.completed), stage: "finishing")
        let windows = TaskDetailWindows(activities: activities)
        windows.show(id)
        let window = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.title == "Homebrew — Upgrade wget" })
        defer { if window.isVisible { window.close() } }
        let closed = expectation(forNotification: NSWindow.willCloseNotification, object: window)
        XCTAssertTrue(activities.clearEndedTask(id))
        wait(for: [closed], timeout: 1)
        XCTAssertFalse(window.isVisible)
    }

    func testSummaryTextIsSelectable() throws {
        let activities = HostActivities()
        _ = try register(in: activities)
        let controller = TaskDetailViewController(model: try makeModel(activities))
        let window = mount(controller.view)
        defer { window.close() }
        func labels(in view: NSView) -> [HostLabel] {
            if let label = view as? HostLabel { return [label] }
            return view.subviews.flatMap(labels(in:))
        }
        let selectable = labels(in: controller.view).filter(\.isSelectable)
        let title = try XCTUnwrap(selectable.first { $0.text == "Upgrade wget" })
        let field = try XCTUnwrap(title.subviews.first as? NSTextField)
        XCTAssertTrue(field.isSelectable)
        XCTAssertFalse(field.isEditable)
        field.selectText(nil)
        let editor = try XCTUnwrap(field.currentEditor())
        XCTAssertEqual(editor.selectedRange, NSRange(location: 0, length: (title.text as NSString).length))
    }

    private func register(in activities: HostActivities, stop: @escaping () -> Void = {}) throws -> String {
        try activities.register(owner: PluginID("brew"), pluginName: "Homebrew", kind: .task(task(.running, stage: "starting")),
                                removesOnStop: false, stop: stop).id
    }

    private func task(_ state: HostTask.State, stage: String) -> HostTask {
        var task = HostTask.sample("Upgrade", state, stage: stage)
        task.package = .init(name: "wget", kind: "formula")
        return task
    }

    private func update(_ activities: HostActivities, _ id: String, state: HostTask.State, stage: String,
                        output: String? = nil, truncated: Bool = false) {
        var task = task(state, stage: stage)
        task.output = output
        task.isOutputTruncated = truncated
        activities.updateTask(id, task)
    }

    private func makeModel(_ activities: HostActivities) throws -> TaskDetailModel {
        TaskDetailModel(activity: try XCTUnwrap(activities.list().first), activities: activities)
    }

    private func mount(_ view: NSView, appearance: NSAppearance? = nil) -> NSWindow {
        _ = NSApplication.shared
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 2000, height: 1500),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView?.addSubview(view)
        return window
    }

    private func progressFrame(in line: Substring) throws -> NSRect {
        let coordinates = try XCTUnwrap(line.split(separator: "@").last).split(separator: ",").compactMap { Double($0) }
        XCTAssertEqual(coordinates.count, 4, String(line))
        let c = try XCTUnwrap(coordinates.count == 4 ? coordinates : nil)
        return NSRect(x: c[0], y: c[1], width: c[2], height: c[3])
    }

}

private final class TaskTwinBackdrop: NSView {
    override var isFlipped: Bool { true }

    static func color(dark: Bool) -> NSColor { HostStyle.rgb(dark ? 0x292B30 : 0xE5EAF4) }

    override func draw(_ dirtyRect: NSRect) {
        Self.color(dark: effectiveAppearance.isDark).setFill()
        dirtyRect.fill()
    }
}
