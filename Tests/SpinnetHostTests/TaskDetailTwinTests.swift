import AppKit
import SpinnetCore
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class TaskDetailTwinTests: XCTestCase {
    private let width: CGFloat = 700
    private let margin: CGFloat = 8

    func testQueued() throws { try compare("task-detail-queued", state: "queued", status: "Queued", stage: "queued") }

    func testSucceeded() throws {
        try compare("task-detail-succeeded", state: "ended", status: "Ended: succeeded", stage: "finished",
                    outcome: "succeeded", output: "==> Installed wget")
    }

    func testAwaitingRestart() throws {
        try compare("task-detail-awaiting-restart", state: "ended", status: "Ended: awaiting restart", stage: "finished",
                    outcome: "awaiting restart", output: "==> Fetching wget\n==> Installed wget", truncated: true)
    }

    func testRunning() throws {
        try compare("task-detail-running", state: "running", status: "Running", stage: "fetching",
                    output: "==> Fetching wget")
    }

    // This twin uses the same pixel and accessibility rules as the shared
    // twin, with a mask for the indeterminate bar and its own frame check.
    private func compare(_ title: String, state: String, status: String, stage: String,
                         outcome: String? = nil, output: String? = nil, truncated: Bool = false) throws {
        let activities = HostActivities()
        let id = try register(in: activities)
        update(activities, id, state: state, status: status, stage: stage, outcome: outcome,
               output: output, truncated: truncated)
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
            let background = TaskTwinBackdrop.color(dark: mode.isDark)
            let original = NSHostingView(rootView: TaskDetailContent(model: model).frame(width: width)
                .padding(margin).background(Color(nsColor: background)))
            let referenceWindow = mount(original, appearance: mode)
            defer { referenceWindow.close() }
            let canvas = original.fittingSize
            let referenceSize = NSSize(width: canvas.width - 2 * margin, height: canvas.height - 2 * margin)
            original.frame.size = canvas
            original.layoutSubtreeIfNeeded()

            candidate.frame.size.width = width
            let measured = candidate.fittingSize
            let delta = NSSize(width: abs(referenceSize.width - measured.width), height: abs(referenceSize.height - measured.height))
            XCTAssertLessThanOrEqual(delta.width, 0.5, "\(referenceSize) vs \(measured)")
            XCTAssertLessThanOrEqual(delta.height, 0.5, "\(referenceSize) vs \(measured)")
            backdrop.frame.size = canvas
            backdrop.needsDisplay = true
            candidate.frame = NSRect(origin: NSPoint(x: margin, y: margin), size: referenceSize)
            candidate.layoutSubtreeIfNeeded()
            assertUnambiguous(candidate)

            var reference = try render(original)
            var bitmap = try render(backdrop)
            let nativeAX = accessibilityDump(of: backdrop)
            let swiftAX = accessibilityDump(of: original)
            if state == "running" {
                let bar = try compareProgress(swiftAX, nativeAX, status: model.activity.localizedStatus)
                reference = try masking(bar, in: reference, with: background)
                bitmap = try masking(bar, in: bitmap, with: background)
            }
            compareAccessibility(swiftAX, nativeAX, activity: model.activity)

            let pixels = try BoardPixelDifference(reference, bitmap)
            let name = "\(title)/\(theme)"
            let metrics = String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt\n",
                                 name, delta.width, delta.height, pixels.changedRatio * 100, pixels.largestRegion)
            FileHandle.standardOutput.write(Data(metrics.utf8))
            XCTAssertTrue(pixels.passes, name)
            if !pixels.passes, let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
                let directory = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for (toolkit, image) in [("swiftui", reference), ("appkit", bitmap)] {
                    try image.representation(using: .png, properties: [:])?
                        .write(to: directory.appendingPathComponent("\(title)-\(theme)-\(toolkit).png"))
                }
            }
        }
    }

    private func compareAccessibility(_ swiftUI: String, _ appKit: String, activity: HostActivity) {
        // The selectable SwiftUI Text drops its specified names. Its
        // representable likewise omits the accessible name and the
        // disabled state of its native Stop button.
        let expected = swiftUI.split(separator: "\n").compactMap { raw -> String? in
            let line = String(raw)
            if line.hasPrefix("AXBusyIndicator ") { return nil }
            if line.hasPrefix("AXStaticText value=\"TASK · HOMEBREW\"") {
                return line.replacingOccurrences(of: "AXStaticText ", with: "AXStaticText label=\"Plugin Homebrew\" ")
            }
            if line.hasPrefix("AXStaticText value=\"\(activity.localizedStatus)\"") {
                return line.replacingOccurrences(of: "AXStaticText ",
                    with: "AXStaticText label=\"Status \(activity.localizedStatus)\" ")
            }
            if line.hasPrefix("AXButton title=\"Stop\"") {
                let named = line.replacingOccurrences(of: "title=\"Stop\"", with: "label=\"Stop \(activity.localizedName)\"")
                return activity.canStop ? named : named.replacingOccurrences(of: " @", with: " disabled @")
            }
            return line
        }.joined(separator: "\n")
        let actual = appKit.split(separator: "\n").filter { !$0.hasPrefix("AXBusyIndicator ") }.joined(separator: "\n")
        let differences = BoardAccessibilityDifference.compare(expected, actual)
        XCTAssertTrue(differences.isEmpty, "\(differences)\nSwiftUI:\n\(swiftUI)\nAppKit:\n\(appKit)")
    }

    private func compareProgress(_ swiftUI: String, _ appKit: String, status: String) throws -> NSRect {
        let swiftLines = swiftUI.split(separator: "\n").filter { $0.hasPrefix("AXBusyIndicator ") }
        let nativeLines = appKit.split(separator: "\n").filter { $0.hasPrefix("AXBusyIndicator ") }
        let label = "label=\"\(status)\""
        XCTAssertEqual(nativeLines.count, 1)
        let original = try XCTUnwrap(swiftLines.first { $0.contains(label) })
        let native = try XCTUnwrap(nativeLines.first { $0.contains(label) })
        XCTAssertTrue(native.contains("value=\"1\""), "The native indicator reports that it is animating")
        let originalFrame = try progressFrame(in: original)
        let candidateFrame = try progressFrame(in: native)
        for (left, right) in zip([originalFrame.minX, originalFrame.minY, originalFrame.width, originalFrame.height],
                                 [candidateFrame.minX, candidateFrame.minY, candidateFrame.width, candidateFrame.height]) {
            XCTAssertEqual(left, right, accuracy: 1)
        }
        return originalFrame.union(candidateFrame).insetBy(dx: -1, dy: -1)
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
        XCTAssertFalse(view.subviews.contains { $0 is NSProgressIndicator })
        for (state, status, stage) in [("running", "Downloading", "fetching"), ("ended", "Ended: succeeded", "finished")] {
            update(activities, id, state: state, status: status, stage: stage, outcome: state == "ended" ? "succeeded" : nil)
            let expectedStatus = try XCTUnwrap(activities.list().first).localizedStatus
            let checked = expectation(description: "Updated to \(state)")
            DispatchQueue.main.async {
                view.layoutSubtreeIfNeeded()
                XCTAssertEqual(view.subviews.contains { $0 is NSProgressIndicator }, state == "running")
                XCTAssertTrue(accessibilityDump(of: view).contains("value=\"\(expectedStatus)\""))
                XCTAssertTrue(accessibilityDump(of: view).contains("label=\"Stage \(stage)\""))
                checked.fulfill()
            }
            wait(for: [checked], timeout: 1)
        }
    }

    func testStopUsesTheModelAndDisablesWhenUnavailable() throws {
        let activities = HostActivities()
        var calls = 0
        let id = try register(in: activities, stop: { calls += 1 })
        update(activities, id, state: "running", status: "Running", stage: "running")
        let controller = TaskDetailViewController(model: try makeModel(activities))
        let window = mount(controller.view)
        defer { window.close() }
        let stop = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? NSButton }.first)
        XCTAssertTrue(stop.isEnabled)
        stop.performClick(nil)
        XCTAssertEqual(calls, 1)
        update(activities, id, state: "ended", status: "Ended: succeeded", stage: "finished")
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
        update(activities, id, state: "ended", status: "Ended: succeeded", stage: "finished")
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
        XCTAssertEqual(selectable.count, 7)
        let title = try XCTUnwrap(selectable.first { $0.text == "Homebrew — Upgrade wget" })
        let field = try XCTUnwrap(title.subviews.first as? NSTextField)
        XCTAssertTrue(field.isSelectable)
        XCTAssertFalse(field.isEditable)
        field.selectText(nil)
        let editor = try XCTUnwrap(field.currentEditor())
        XCTAssertEqual(editor.selectedRange, NSRange(location: 0, length: (title.text as NSString).length))
    }

    private func register(in activities: HostActivities, stop: @escaping () -> Void = {}) throws -> String {
        let task = try activities.register(owner: PluginID("brew"), pluginName: "Homebrew", kind: "task",
                                           status: "Queued", removesOnStop: false, stop: stop)
        update(activities, task.id, state: "queued", status: "Queued", stage: "queued")
        return task.id
    }

    private func update(_ activities: HostActivities, _ id: String, state: String, status: String, stage: String,
                        outcome: String? = nil, output: String? = nil, truncated: Bool = false) {
        var detail: [String: JSONValue] = ["name": .string("Upgrade wget"), "status": .string(state), "stage": .string(stage)]
        if let outcome { detail["result"] = .object(["outcome": .string(outcome)]) }
        if let output { detail["output"] = .string(output) }
        if truncated { detail["output_truncated"] = .bool(true) }
        activities.updateTask(id, status: status, detail: .object(detail))
    }

    private func makeModel(_ activities: HostActivities) throws -> TaskDetailModel {
        TaskDetailModel(activity: try XCTUnwrap(activities.list().first), activities: activities)
    }

    private func mount(_ view: NSView, appearance: NSAppearance? = nil) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 2000, height: 1500),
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

    private func masking(_ rect: NSRect, in bitmap: NSBitmapImageRep, with color: NSColor) throws -> NSBitmapImageRep {
        let scale = CGFloat(bitmap.pixelsWide) / bitmap.size.width
        let context = try XCTUnwrap(CGContext(data: nil, width: bitmap.pixelsWide, height: bitmap.pixelsHigh,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(try XCTUnwrap(bitmap.cgImage),
                     in: NSRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh))
        context.setFillColor(color.cgColor)
        context.fill(NSRect(x: scale * rect.minX, y: scale * (bitmap.size.height - rect.maxY),
                            width: scale * rect.width, height: scale * rect.height).integral)
        let masked = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        masked.size = bitmap.size
        return masked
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
