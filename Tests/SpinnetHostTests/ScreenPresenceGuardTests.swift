import AppKit
import XCTest
import SpinnetWindowing

/// A test run must leave the user's front App in front and put nothing on
/// screen. `HostScreenPresence` is the one place Spinnet activates an App,
/// changes its activation policy or shows a window that is not a Host window;
/// Host windows draw themselves transparent in a test run. This keeps every
/// other path out of the Host and its tests.
final class ScreenPresenceGuardTests: XCTestCase {
    private struct Rule {
        let pattern: NSRegularExpression
        let fix: String
        /// Receivers of `activate()` that are not running Apps.
        var allowedReceivers: Set<String> = []

        init(_ pattern: String, _ fix: String, allowedReceivers: Set<String> = []) {
            // A bad pattern is a bug in this file, found by the first run.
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
             // ActivationModel enters an Activation Code; FakeApps is a test double.
             allowedReceivers: ["activation", "apps"]),
        Rule(#"(?<!HostScreenPresence)\.setActivationPolicy\("#,
             "change the activation policy with HostScreenPresence.setActivationPolicy(_:)"),
        Rule(#"\b(?:NSWindow|NSPanel)\s*\(|\bclass\s+\w+\s*:\s*(?:NSWindow|NSPanel)\b"#,
             "make a HostWindow or HostPanel, which a test run draws transparent"),
        Rule(#"\b(?:NSAlert|NSOpenPanel|NSSavePanel)\s*\(\s*\)"#,
             "make AppKit dialogs with HostDialogs"),
        Rule(#"\.show\(relativeTo:"#,
             "show a popover with HostScreenPresence.show(_:relativeTo:of:preferredEdge:)"),
        Rule(#"\bNSStatusBar\.system\.statusItem\("#,
             "make the Status Item with HostScreenPresence.makeStatusItem(withLength:)")
    ]

    private static func violations(in source: String, path: String) -> [String] {
        var found: [String] = []
        for (index, fullLine) in source.components(separatedBy: .newlines).enumerated() {
            // Comments may name the calls they explain.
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
            These lines would take focus from the user's App or show a window during a test run. \
            Go through HostScreenPresence (Sources/SpinnetWindowing) instead:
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
            "let item = NSStatusBar.system.statusItem(withLength: 22)"
        ]
        for sample in samples {
            XCTAssertEqual(Self.violations(in: sample, path: "sample").count, 1, sample)
        }
        let allowed = [
            "HostScreenPresence.activateSpinnet()",
            "HostScreenPresence.activate(app)",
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

    /// The opacity the window server draws the window at, or nil while it
    /// is not on screen.
    private func drawnAlpha(_ window: NSWindow) -> Double? {
        let all = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
        guard let info = all.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue == window.windowNumber }),
              (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue == true else { return nil }
        return (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue
    }

    private func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The seam itself: a test run's Host window is ordered in and keeps the
    /// opacity its code set, but the window server draws nothing.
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
            window.makeKeyAndOrderFront(nil)
            defer { window.orderOut(nil) }
            window.alphaValue = 0.6
            pump(0.05)
            XCTAssertTrue(window.isVisible)
            XCTAssertEqual(window.requestedAlphaValue, 0.6, accuracy: 0.001, "Tests read back what the code set")
            XCTAssertEqual(window.animationBehavior, .none, "AppKit's order animations draw the window opaque")
            XCTAssertEqual(drawnAlpha(window), 0, "\(type(of: window)) is on screen but must not be seen during a test run")
        }
    }

    /// AppKit's sheet animation draws a sheet at the opacity `alphaValue`
    /// reports; a Host window reporting the opacity its code asked for put
    /// every Settings sheet on screen during a test run.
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
}
