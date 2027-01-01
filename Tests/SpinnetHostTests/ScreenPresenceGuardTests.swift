import AppKit
import SpinnetKeyboardGuard
import SpinnetWindowing
import XCTest

/// A test run must leave the user's front App in front and put nothing on
/// screen. `HostScreenPresence` is the one place Spinnet activates an App,
/// changes its activation policy or shows a window that is not a Host window;
/// Host windows draw themselves transparent and let clicks through in a test run. This keeps every
/// other path out of the Host and its tests.
final class ScreenPresenceGuardTests: XCTestCase {
    private struct Rule {
        let pattern: NSRegularExpression
        let fix: String
        var allowedReceivers: Set<String> = []

        init(_ pattern: String, _ fix: String, allowedReceivers: Set<String> = []) {
            self.pattern = try! NSRegularExpression(pattern: pattern)
            self.fix = fix
            self.allowedReceivers = allowedReceivers
        }
    }

    private static let rules = [
        Rule(#"\bNSApp\??\.activate\(|\bNSApplication\.shared\.activate\(|\bactivate\(ignoringOtherApps:"#,
             "activate Spinnet with HostScreenPresence.activateSpinnet()"),
        Rule(#"\b(?!NSApp\b)(\w+)\??\.activate\((?:options:[^)]*)?\)"#,
             "activate another App with HostScreenPresence.activate(_:)",
             allowedReceivers: ["activation", "apps"]),
        Rule(#"(?<!HostScreenPresence)\.setActivationPolicy\("#,
             "change the activation policy with HostScreenPresence.setActivationPolicy(_:)"),
        Rule(#"\b(?:NSWindow|NSPanel)\s*\(|\bclass\s+\w+\s*:\s*(?:NSWindow|NSPanel)\b"#,
             "make a HostWindow or HostPanel, which a test run draws transparent"),
        Rule(#"\b(?:NSAlert|NSOpenPanel|NSSavePanel)\s*\(\s*\)"#,
             "make AppKit dialogs with HostDialogs"),
        Rule(#"\.show\(relativeTo:"#,
             "show a popover with HostScreenPresence.show(_:relativeTo:of:preferredEdge:)"),
        Rule(#"\.beginSheetModal\("#,
             "show an alert as a sheet with HostScreenPresence.beginSheet(_:for:completionHandler:)"),
        Rule(#"\bNSStatusBar\.system\.statusItem\("#,
             "make the Status Item with HostScreenPresence.makeStatusItem(withLength:)"),
        Rule(#"\b(?:CGEvent\.tapCreate|CGEventTapCreate|NSEvent\.addGlobalMonitorForEvents|RegisterEventHotKey)\s*\("#,
             "use HostSystemInput for system monitors and global shortcuts"),
        Rule(#"\.post(?:ToPid\s*\(|\s*\(\s*tap:)|\b(?:CGEventPost|CGEventPostToPid|CGWarpMouseCursorPosition)\s*\("#,
             "send system input through HostSystemInput or inject a test recorder"),
        Rule(#"\b(?:NSCursor\s*\.\s*\w+|\w*[Cc]ursor)\s*\)?\s*\.\s*(?:set|push)\s*\(|\bNSCursor\s*\.\s*(?:hide|unhide|pop|setHiddenUntilMouseMoves)\s*\("#,
             "change the cursor through HostSystemInput.setCursor(_:)"),
        Rule(#"\b(?:AXIsProcessTrustedWithOptions|CGRequestScreenCaptureAccess)\s*\("#,
             "request permissions through HostScreenPresence")
    ]

    private static func violations(in source: String, path: String) -> [String] {
        var found: [String] = []
        for (index, fullLine) in source.components(separatedBy: .newlines).enumerated() {
            let line = fullLine.range(of: "//").map { String(fullLine[..<$0.lowerBound]) } ?? fullLine
            let range = NSRange(line.startIndex..., in: line)
            for rule in rules {
                for match in rule.pattern.matches(in: line, range: range) {
                    if match.numberOfRanges > 1, let receiver = Range(match.range(at: 1), in: line),
                       rule.allowedReceivers.contains(String(line[receiver])) { continue }
                    let text = Range(match.range, in: line).map { String(line[$0]) } ?? ""
                    found.append("\(path):\(index + 1): `\(text)`: \(rule.fix)")
                }
            }
        }
        return found
    }

    func testOnlyTheScreenPresenceSeamActivatesOrShowsNonHostWindows() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let ownFile = URL(fileURLWithPath: #filePath).lastPathComponent
        var checked = 0
        var found: [String] = []
        for folder in ["Sources/SpinnetHost", "Tests/SpinnetHostTests", "Tests/Support"] {
            let base = root.appendingPathComponent(folder, isDirectory: true)
            let files = try XCTUnwrap(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" && file.lastPathComponent != ownFile {
                checked += 1
                let path = folder + "/" + String(file.path.dropFirst(base.path.count + 1))
                found += Self.violations(in: try String(contentsOf: file, encoding: .utf8), path: path)
            }
        }
        XCTAssertGreaterThan(checked, 100, "Too few Swift files were checked under \(root.path)")
        XCTAssertTrue(found.isEmpty, """
            These lines can affect the user's desktop or input during a test run. \
            Use the protected entry points in Sources/SpinnetWindowing:
            \(found.sorted().joined(separator: "\n"))
            """)
    }

    func testGuardReportsEachWayAroundTheSeam() {
        let samples = [
            "NSApp.activate(ignoringOtherApps: true)",
            "NSApp?.activate(ignoringOtherApps: true)",
            "if #available(macOS 14, *) { NSApp.activate() }",
            "target.activate()",
            "app.activate(options: [.activateAllWindows])",
            "NSApp.setActivationPolicy(.regular)",
            "let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)",
            "let panel = NSPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)",
            "final class Sheet: NSPanel {",
            "let alert = NSAlert()",
            "popover.show(relativeTo: view.bounds, of: view, preferredEdge: .maxY)",
            "alert.beginSheetModal(for: window) { _ in }",
            "let item = NSStatusBar.system.statusItem(withLength: 22)",
            "let tap = CGEvent.tapCreate(",
            "NSEvent.addGlobalMonitorForEvents(matching: .keyDown)",
            "RegisterEventHotKey(key, modifiers, id, target, 0, &ref)",
            "event.post(tap: .cghidEventTap)",
            "event.postToPid(process)",
            "CGWarpMouseCursorPosition(point)",
            "NSCursor.closedHand.set()",
            "(removing ? NSCursor.disappearingItem : NSCursor.arrow).set()",
            "cursor.set()",
            "NSCursor.hide()",
            "AXIsProcessTrustedWithOptions(options)",
            "CGRequestScreenCaptureAccess()"
        ]
        for sample in samples {
            XCTAssertEqual(Self.violations(in: sample, path: "sample").count, 1, sample)
        }
        let allowed = [
            "HostScreenPresence.activateSpinnet()",
            "HostScreenPresence.activate(app)",
            "HostSystemInput.post(event, to: process)",
            "HostSystemInput.setCursor(.closedHand)",
            "let image = NSCursor.arrow.image",
            "HostSystemInput.tapCreate(tap: .cgSessionEventTap,",
            "NSApp.postEvent(event, atStart: false)",
            "_ = HostScreenPresence.setActivationPolicy(.accessory)",
            "let window = HostWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)",
            "func windowShouldClose(_ sender: NSWindow) -> Bool {",
            "let level = NSWindow.Level.floating",
            "XCTAssertTrue(activation.activate())",
            "let alert = HostDialogs.makeAlert()",
            "// NSApp.activate(ignoringOtherApps: true) is never called here"
        ]
        for sample in allowed {
            XCTAssertEqual(Self.violations(in: sample, path: "sample"), [], sample)
        }
    }

    @MainActor
    func testShowingTestWindowsCannotEnableSystemInputOrPermissionPrompts() {
        final class RecordingCursor: NSCursor {
            override func set() { XCTFail("Tests must not set the system cursor") }
        }
        XCTAssertTrue(HostScreenPresence.isRunningTests)
        let cursor = RecordingCursor(image: NSCursor.arrow.image, hotSpot: NSCursor.arrow.hotSpot)
        HostSystemInput.setCursor(cursor)
        let original = HostScreenPresence.isHeadless
        defer { HostScreenPresence.isHeadless = original }
        HostScreenPresence.isHeadless = false
        HostSystemInput.setCursor(cursor)
        XCTAssertTrue(HostScreenPresence.isRunningTests)
        XCTAssertNil(HostSystemInput.monitor(matching: []) { _ in XCTFail("Unexpected global event") })
    }

    private func drawnAlpha(_ window: NSWindow) -> Double? {
        let all = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
        guard let info = all.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue == window.windowNumber }),
              (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue == true else { return nil }
        return (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue
    }

    private func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    @MainActor
    func testHostWindowIsOrderedInButDrawnTransparentInATestRun() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "The window server reports no screen")
        XCTAssertTrue(HostScreenPresence.isHeadless, "XCTest is loaded, so the Host is headless")
        _ = NSApplication.shared
        for window in [HostWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.titled],
                                  backing: .buffered, defer: false),
                       HostPanel(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.titled],
                                 backing: .buffered, defer: false),
                       HostFeedbackPanel(contentRect: NSRect(x: 200, y: 200, width: 300, height: 40))] as [NSWindow] {
            window.isReleasedWhenClosed = false
            (window as? NSPanel)?.hidesOnDeactivate = false
            if window.canBecomeKey {
                window.makeKeyAndOrderFront(nil)
            } else {
                window.orderFront(nil)
            }
            defer { window.orderOut(nil) }
            window.alphaValue = 0.6
            pump(0.05)
            XCTAssertTrue(window.isVisible)
            if window is HostFeedbackPanel { XCTAssertFalse(window.isKeyWindow) }
            XCTAssertEqual(window.requestedAlphaValue, 0.6, accuracy: 0.001, "Tests read back what the code set")
            XCTAssertEqual(window.animationBehavior, .none, "AppKit's order animations draw the window opaque")
            XCTAssertEqual(drawnAlpha(window), 0, "\(type(of: window)) is on screen but must not be seen during a test run")
            XCTAssertFalse(window.requestedIgnoresMouseEvents, "Tests read back what the code set")
            XCTAssertNotEqual(NSWindow.windowNumber(at: NSPoint(x: window.frame.midX, y: window.frame.midY),
                                                    belowWindowWithWindowNumber: 0), window.windowNumber,
                              "The user's click must pass through \(type(of: window)) during a test run")
        }
    }

    @MainActor
    func testAKeyWindowLeavesTheUsersKeyboardAlone() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "The window server reports no screen")
        _ = NSApplication.shared
        // Off the screen: with the guard broken, this test takes the keyboard.
        let panel = HostPanel(contentRect: NSRect(x: -4000, y: -4000, width: 300, height: 200),
                              styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        let user = SpinnetKeyboardProcess()
        XCTAssertNotEqual(user, 0, "The window server no longer says which process has the keyboard")
        panel.makeKeyAndOrderFront(nil)
        defer { panel.orderOut(nil) }
        for _ in 0..<5 {
            pump(0.03)
            XCTAssertTrue(panel.isKeyWindow, "Tests type into a key window")
            XCTAssertNotEqual(SpinnetKeyboardProcess(), getpid(),
                              "The user's keys go to the test run; see Tests/KeyboardGuard")
        }
    }

    @MainActor
    func testTheUsersPointerIsNeverOverAWindowInATestRun() {
        _ = NSApplication.shared
        let frame = NSRect(x: NSEvent.mouseLocation.x - 200, y: NSEvent.mouseLocation.y - 200, width: 400, height: 400)
        for window in [HostWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false),
                       HostPanel(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)] as [NSWindow] {
            window.isReleasedWhenClosed = false
            XCTAssertFalse(NSRect(origin: .zero, size: frame.size).contains(window.mouseLocationOutsideOfEventStream),
                           "\(type(of: window)) saw the user's pointer over it")
        }
    }

    @MainActor
    func testASheetOnAHostWindowStaysTransparentWhileItOpensAndCloses() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "The window server reports no screen")
        _ = NSApplication.shared
        let parent = HostWindow(contentRect: NSRect(x: 300, y: 300, width: 600, height: 500), styleMask: [.titled],
                                backing: .buffered, defer: false)
        parent.isReleasedWhenClosed = false
        parent.makeKeyAndOrderFront(nil)
        defer { parent.orderOut(nil) }
        let sheet = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled],
                               backing: .buffered, defer: false)
        var drawn: [Double?] = []
        parent.beginSheet(sheet)
        for _ in 0..<8 { pump(0.05); drawn.append(drawnAlpha(sheet)) }
        XCTAssertTrue(parent.attachedSheet === sheet)
        parent.endSheet(sheet)
        for _ in 0..<6 { drawn.append(drawnAlpha(sheet)); pump(0.05) }
        let onScreen = drawn.compactMap { $0 }
        XCTAssertFalse(onScreen.isEmpty, "The sheet was never on screen")
        XCTAssertEqual(onScreen.max(), 0, "Drawn opacity while the sheet opened and closed: \(drawn)")
    }

    @MainActor
    func testAnAlertLetsClicksThroughWhileItIsUp() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "The window server reports no screen")
        _ = NSApplication.shared
        let parent = HostWindow(contentRect: NSRect(x: 300, y: 300, width: 600, height: 500), styleMask: [.titled],
                                backing: .buffered, defer: false)
        parent.isReleasedWhenClosed = false
        parent.orderFront(nil)
        defer { parent.orderOut(nil) }
        let alert = HostDialogs.makeAlert()
        alert.messageText = "Clear History?"
        pump(0.2)
        let watch = ClickWatch(at: NSPoint(x: parent.frame.midX, y: parent.frame.midY))
        HostScreenPresence.beginSheet(alert, for: parent)
        Thread.sleep(forTimeInterval: 0.1)
        let observation = watch.stop()
        XCTAssertGreaterThan(observation.samples, 0, "No click targets were sampled while the alert opened")
        XCTAssertEqual(observation.hits, 0, "The alert took clicks while it opened")
        defer { parent.endSheet(alert.window) }
        for turn in 0..<8 {
            if turn > 0 { pump(0.05) } else { Thread.sleep(forTimeInterval: 0.1) }
            XCTAssertTrue(alert.window.isVisible)
            let own = Set(NSApp.windows.map(\.windowNumber))
            XCTAssertTrue(NSApp.windows.allSatisfy { !$0.isVisible || $0.alphaValue == 0 })
            for x in stride(from: parent.frame.minX + 10, to: parent.frame.maxX, by: 40) {
                for y in stride(from: parent.frame.minY + 10, to: parent.frame.maxY, by: 40) {
                    let hit = NSWindow.windowNumber(at: NSPoint(x: x, y: y), belowWindowWithWindowNumber: 0)
                    guard own.contains(hit) else { continue }
                    let window = NSApp.window(withWindowNumber: hit)
                    return XCTFail("Turn \(turn): a click at \(x), \(y) reaches \(window.map { "\(type(of: $0)), ignoring the mouse: \($0.ignoresMouseEvents)" } ?? "a test window")")
                }
            }
        }
    }
}

private final class ClickWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var samples = 0
    private var hits = 0
    private let done = XCTestExpectation(description: "Stopped checking the alert's click targets")

    init(at point: NSPoint) {
        DispatchQueue.global(qos: .userInteractive).async { [self] in
            while !lock.withLock({ stopped }) {
                let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
                let info = number > 0
                    ? CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number)) as? [[String: Any]] : nil
                lock.withLock {
                    samples += 1
                    if info?.first?[kCGWindowOwnerPID as String] as? Int32 == getpid() { hits += 1 }
                }
                usleep(5_000)
            }
            done.fulfill()
        }
    }

    func stop() -> (samples: Int, hits: Int) {
        lock.withLock { stopped = true }
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 2), .completed)
        return lock.withLock { (samples, hits) }
    }
}
