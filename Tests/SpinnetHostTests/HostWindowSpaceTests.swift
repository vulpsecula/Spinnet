import AppKit
@testable import SpinnetCore
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

/// Every Host window belongs to the Desktop it was shown on. None joins all
/// Spaces, so none is drawn on, or reachable from, another Desktop. The one
/// exception is the toast and Action feedback chip, which floats over every
/// Desktop (DESIGN.md, Action feedback) and takes neither focus nor, without
/// an action, clicks.
final class HostWindowSpaceTests: XCTestCase {
    func testProductionWindowsCannotBypassTheSharedWindowBoundary() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let bypass = try NSRegularExpression(pattern:
            #"\b(?:NSWindow|NSPanel|NSAlert|NSOpenPanel|NSSavePanel)\s*(?:\.init\s*)?\(|\bclass\s+\w+\s*:\s*(?:AppKit\.)?(?:NSWindow|NSPanel)\b|\.(?:canJoinAllSpaces|moveToActiveSpace)\b"#)
        var scanned = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            // The windowing module owns AppKit construction and Desktop policy.
            if file.pathComponents.contains("SpinnetWindowing") { continue }
            scanned += 1
            let source = try String(contentsOf: file, encoding: .utf8)
            XCTAssertNil(bypass.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
                         "\(file.path) bypasses SpinnetWindowing; use its window, panel or dialog entry points")
        }
        XCTAssertGreaterThan(scanned, 0)
    }

    func testRuntimeMenuShowsOnlyOnTheActiveDesktop() throws {
        let menu = MenuPresentationController(items: [.empty, .empty, .empty])
        defer { menu.dismiss() }

        menu.open(at: try centreOfMainScreen())

        let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
        assertStaysOnOneDesktop(panel)
    }

    func testSwitchingDesktopDismissesTheOpenMenu() throws {
        let menu = MenuPresentationController(items: [.empty, .empty, .empty])
        var dismissals = 0
        menu.onDismiss = { dismissals += 1 }
        menu.open(at: try centreOfMainScreen())

        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: NSWorkspace.shared
        )

        XCTAssertFalse(menu.isOpen)
        XCTAssertEqual(dismissals, 1)
        XCTAssertNil(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
    }

    func testFeedbackFloatsOverEveryDesktop() throws {
        let presenter = HostFeedbackPresenter()
        defer { presenter.dismiss() }

        presenter.showMessage("Hello")

        assertFloatsOverEveryDesktop(try visibleWindow(labelled: "Spinnet feedback"))
    }

    func testAToastFloatsOverEveryDesktop() throws {
        _ = NSApplication.shared
        let presenter = HostToastPresenter(schedule: { _, _ in })
        defer { presenter.dismiss() }

        presenter.show("Copied")

        assertFloatsOverEveryDesktop(try visibleWindow(labelled: "Spinnet toast"))
    }

    func testAPluginViewShowsOnlyOnTheActiveDesktop() throws {
        let harness = try PluginViewHarness()
        try harness.present(PluginViewHarness.form(title: "Space Check"))
        let window = PluginViewPanelWindow(model: try XCTUnwrap(harness.windows.model(for: harness.pluginID)))
        defer { window.close() }

        window.show(near: try centreOfMainScreen())

        assertStaysOnOneDesktop(try visibleWindow(labelled: "Space Check"))
    }

    func testAHostConfirmationShowsOnlyOnTheActiveDesktop() throws {
        _ = NSApplication.shared
        let action = try ActionConfiguration(id: ActionID("upgrade"), pluginID: PluginID("test.homebrew"),
            command: CommandDeclaration(id: CommandID("upgrade"), title: "Upgrade", execution: .javascript,
                                        script: "upgrade.js"), input: .null)
        let details = try HostConfirmationDetails(title: "Packages and Changes", summary: "Selected packages",
            rows: [.init(id: "formula/wget", title: "Upgrade wget", detail: "1.24 → 1.25")])
        let confirmation = HostConfirmation(title: "Confirm Upgrade", message: "Upgrade the selected package",
                                            confirmTitle: "Upgrade", isDestructive: true, details: details)
        let presenter = HostConfirmationPanel()
        let dismiss = presenter.confirm(confirmation, for: action) { _ in
            XCTFail("Showing or dismissing the panel must not confirm the operation")
        }
        defer { dismiss() }

        let panels = NSApp.windows.filter { $0 is ConfirmationNSPanel && $0.isVisible }
        XCTAssertEqual(panels.count, 1)
        assertStaysOnOneDesktop(try XCTUnwrap(panels.first))
    }

    /// An unpinned view sits at the normal window level, where ordering a
    /// window of an App that is not active puts it behind the active App's
    /// windows; it must still appear in front of the App the user works in.
    func testAPluginViewAppearsInFrontOfTheActiveApp() throws {
        let front = try XCTUnwrap(NSWorkspace.shared.frontmostApplication)
        guard front.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            throw XCTSkip("The tests are the active App, so there is no other App to be in front of")
        }
        let harness = try PluginViewHarness()
        try harness.present(PluginViewHarness.form(title: "Order Check"))
        let window = PluginViewPanelWindow(model: try XCTUnwrap(harness.windows.model(for: harness.pluginID)))
        defer { window.close() }

        window.show(near: try centreOfMainScreen())
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        let number = try XCTUnwrap(window.contentView?.window?.windowNumber)
        let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let panelIndex = try XCTUnwrap(onScreen.firstIndex { $0[kCGWindowNumber as String] as? Int == number })
        guard let frontIndex = onScreen.firstIndex(where: {
            $0[kCGWindowOwnerPID as String] as? Int32 == front.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0
        }) else { throw XCTSkip("The active App shows no normal window") }
        XCTAssertLessThan(panelIndex, frontIndex, "The view is behind the active App's window")
    }

    private func assertFloatsOverEveryDesktop(_ window: NSWindow, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(window is HostFeedbackPanel, file: file, line: line)
        XCTAssertTrue(window.collectionBehavior.contains(.canJoinAllSpaces), file: file, line: line)
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenAuxiliary), file: file, line: line)
        XCTAssertFalse(window.canBecomeKey || window.canBecomeMain, file: file, line: line)
    }

    private func assertStaysOnOneDesktop(_ window: NSWindow, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(window.collectionBehavior.contains(.moveToActiveSpace), file: file, line: line)
        XCTAssertFalse(window.collectionBehavior.contains(.canJoinAllSpaces), file: file, line: line)
    }

    private func visibleWindow(labelled label: String) throws -> NSWindow {
        try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.accessibilityLabel() == label })
    }

    private func centreOfMainScreen() throws -> CGPoint {
        let frame = try XCTUnwrap(NSScreen.main).visibleFrame
        return CGPoint(x: frame.midX, y: frame.midY)
    }
}
