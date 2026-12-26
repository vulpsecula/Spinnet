import AppKit
import SpinnetCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class PluginViewTwinTests: XCTestCase {
    // MARK: - Settings row

    func testSettingsRowTwin() throws {
        let view: JSONValue = .object([
            "title": .string("Translate"),
            "settings": .array([
                .object(["key": .string("shout")]),
                .object(["key": .string("tone")]),
                .object(["key": .string("from"), "swap_with": .string("into")]),
                .object(["key": .string("into")])
            ]),
            "actions": .array([.object(["id": .string("go"), "title": .string("Go")])])
        ])
        try compareWholeView("plugin-view/settings-row", view: view)
    }

    // MARK: - Form

    func testFormAllFieldKindsWithSubmitButtonTwin() throws {
        let view: JSONValue = .object([
            "title": .string("Compose"),
            "form": .object([
                "fields": .array([
                    .object(["key": .string("name"), "kind": .string("text"), "title": .string("Name"),
                             "placeholder": .string("Your name"), "value": .string("Ada")]),
                    .object(["key": .string("notes"), "kind": .string("multiline_text"), "title": .string("Notes"),
                             "placeholder": .string("Write a note"), "value": .string("Line one\nLine two")]),
                    .object(["key": .string("tone"), "kind": .string("choice"), "title": .string("Tone"),
                             "value": .string("warm"),
                             "choices": .array([.string("plain"), .string("warm")]),
                             "choice_titles": .array([.string("Plain"), .string("Warm")])]),
                    .object(["key": .string("include"), "kind": .string("toggle"), "title": .string("Include signature"),
                             "value": .bool(true)])
                ]),
                "submit_title": .string("Send")
            ])
        ])
        try compareWholeView("plugin-view/form-all-kinds", view: view)
    }

    func testFormSubmitsOnReturnWithStatusAndAccentTwin() throws {
        let view: JSONValue = .object([
            "title": .string("Lookup"),
            "form": .object([
                "fields": .array([
                    .object(["key": .string("query"), "kind": .string("text"), "title": .string("Query"),
                             "placeholder": .string("Search"), "value": .string("swift"),
                             "status": .string("3 matches found"), "accent": .string("green")]),
                    .object(["key": .string("filter"), "kind": .string("text"), "title": .string("Filter"),
                             "placeholder": .string("Optional"), "status": .string("Using default scope")])
                ]),
                "submit_on_return": .bool(true)
            ])
        ])
        try compareWholeView("plugin-view/form-return-status", view: view)
    }

    func testOneLineFieldBoxFocusedAndUnfocusedTwin() throws {
        let cases: [(name: String, status: String?, accent: PluginViewAccent?, focused: Bool)] = [
            ("plain-unfocused", nil, nil, false),
            ("plain-focused", nil, nil, true),
            ("status-secondary-unfocused", "Checking input…", nil, false),
            ("status-accent-unfocused", "Valid expression", .green, false),
            ("status-accent-focused", "Invalid syntax near line 1", .red, true)
        ]
        for entry in cases {
            try checkAppearance("plugin-view/field/\(entry.name)", width: 412, margin: 12) {
                let field = PluginViewTextFieldBoxView(text: "hello", onChange: { _ in }, onSubmit: {})
                field.update(title: "Expression", placeholder: "Enter expression", text: "hello",
                             status: entry.status, accent: entry.accent)
                field.overrideFocused = entry.focused
                return field
            }
        }
    }

    // MARK: - Detail

    func testDetailMarkdownAndOneSectionTwin() throws {
        let markdown = "Read **bold**, *italic*, and `code` at [the docs](https://example.com).\n```\nlet answer = 42\n```"
        let view = PluginViewHarness.detail(sections: [
            .object(["id": .string("doc"), "title": .string("Overview"), "text": .string(markdown)])
        ])
        try compareWholeView("plugin-view/detail-markdown", view: view)
    }

    func testDetailStatesLoadingTextAndFailureTwin() throws {
        let longText = Array(repeating: "This section carries enough text to push the four-section detail past the 380-point cap.", count: 4)
            .joined(separator: " ")
        let view = PluginViewHarness.detail(sections: [
            .object(["id": .string("s1"), "title": .string("Summary"), "text": .string(longText)]),
            .object(["id": .string("s2"), "title": .string("Pending"), "fetch": .object(["mode": .string("show")])]),
            .object(["id": .string("s3"), "title": .string("Remote"), "fetch": .object(["mode": .string("show")])]),
            .object(["id": .string("s4"), "fetch": .object(["mode": .string("show")])])
        ])
        try compareWholeView("plugin-view/detail-four-sections", view: view, hasSpinner: true) { harness, _ in
            harness.provider.states["s2"] = .loading
            harness.provider.states["s3"] = .text("Fetched plain text from the remote service.")
            harness.provider.states["s4"] = .failed("Could not reach the remote host.")
        }
    }

    func testDetailHeightCapTwin() throws {
        let paragraph = "The Host lays out the full section before applying the Detail viewport height. "
        let sections: [JSONValue] = (1...4).map { index in
            .object(["id": .string("section-\(index)"), "title": .string("Section \(index)"),
                     "text": .string(String(repeating: paragraph, count: index == 4 ? 16 : 2))])
        }
        try compareWholeView("plugin-view/detail-height-cap", view: PluginViewHarness.detail(sections: sections),
                             detailHeight: 380)
    }

    // MARK: - Actions

    func testActionsRowWrappingProminentTargetAndShortcutTwin() throws {
        let view: JSONValue = .object([
            "title": .string("Reply"),
            "actions": .array([
                .object(["id": .string("send"), "title": .string("Send Reply to Thread")]),
                .object(["title": .string("Insert Draft"), "perform": .string("selection.replace"), "text": .string("Hello")]),
                .object(["id": .string("copy"), "title": .string("Copy Formatted Output"), "shortcut": .string("cmd+1")])
            ])
        ])
        try compareWholeView("plugin-view/actions-row", view: view, showsInsertionTarget: true)
    }

    // MARK: - Frame states (error + repair, operation progress, target line, toast)

    func testFrameErrorProgressTargetAndToastTwin() throws {
        let view: JSONValue = .object([
            "title": .string("Exporter"),
            "subtitle": .string("Markdown"),
            "shows_insertion_target": .bool(true),
            "detail": .object(["sections": .array([
                .object(["id": .string("preview"), "title": .string("Preview"), "text": .string("Ready to export.")])
            ])]),
            "actions": .array([
                .object(["title": .string("Copy"), "perform": .string("clipboard.write"), "text": .string("Ready")])
            ])
        ])
        try compareWholeView("plugin-view/frame-states", view: view, showsInsertionTarget: true,
                             reduceMotion: true) { harness, model in
            harness.grants = []
            model.choose(model.description.actions[0]) // Triggers capabilityDenied error with repair route.
            let presentation = PluginViewPresentation(view: view, isBusy: false, error: nil,
                                                      isPerformingOperation: true, operationProgress: "Exporting to Notes…")
            model.update(presentation, description: model.description, newView: false, answersTyping: false, presentedAnew: false)
            model.showToast("Copied to the clipboard")
        }
    }

    // MARK: - Whole views (including plugin-view-form board)

    func testPluginViewFormBoardTwin() throws {
        let view = PluginViewHarness.form(
            title: "Greeter",
            fields: [
                .object(["key": .string("name"), "kind": .string("text"), "title": .string("Name")]),
                .object(["key": .string("greet"), "kind": .string("toggle"), "title": .string("Include a greeting")])
            ],
            actions: [.object(["id": .string("greet"), "title": .string("Greet")])]
        )
        try compareWholeView("plugin-view/board-form", view: view)
    }

    // MARK: - Helpers

    private func compareWholeView(_ name: String, view: JSONValue, showsInsertionTarget: Bool = false,
                                  hasSpinner: Bool = false, reduceMotion: Bool = false,
                                  detailHeight: CGFloat? = nil,
                                  configure: (PluginViewHarness, PluginViewModel) -> Void = { _, _ in }) throws {
        let previousAppearance = NSApplication.shared.appearance
        let previousReduce = UserDefaults.standard.object(forKey: HostStyle.reduceMotionDefaultsKey)
        defer {
            NSApp.appearance = previousAppearance
            UserDefaults.standard.set(previousReduce, forKey: HostStyle.reduceMotionDefaultsKey)
        }
        if reduceMotion { UserDefaults.standard.set(true, forKey: HostStyle.reduceMotionDefaultsKey) }
        Self.enableAccessibility()

        var live: (window: NSWindow, controller: PluginViewViewController, model: PluginViewModel, harness: PluginViewHarness)?
        defer { live?.window.close() }
        for appearance: NSAppearance.Name in [.aqua, .darkAqua] {
            let mode = try XCTUnwrap(NSAppearance(named: appearance))
            NSApp.appearance = mode
            let (appKitHarness, appKitModel) = try makeModel(view: view, showsInsertionTarget: showsInsertionTarget, configure: configure)

            let width = PluginViewPanelWindow.width
            let fill = PluginPanelFill()
            var candidateSize = NSSize.zero
            var candidateMinimum: CGFloat = 0
            fill.onContentSize = { candidateSize = $0 }
            fill.onMinimumHeight = { candidateMinimum = $0 }
            let controller = PluginViewViewController(model: appKitModel, fill: fill)
            let newWindow = mount(controller.view, width: width, appearance: mode)
            defer { if live?.window !== newWindow { newWindow.close() } }
            controller.view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            controller.view.layoutSubtreeIfNeeded()

            let id = "\(name)/\(appearance == .aqua ? "light" : "dark")"
            XCTAssertEqual(candidateSize.width, width, accuracy: 0.5, id)
            XCTAssertGreaterThan(candidateSize.height, 0, id)
            XCTAssertEqual(candidateMinimum, 0, id)
            newWindow.setContentSize(candidateSize)
            controller.view.layoutSubtreeIfNeeded()
            if let detailHeight {
                let detail = try XCTUnwrap(Self.descendants(in: controller.view).compactMap { $0 as? PluginViewDetailView }.first)
                XCTAssertEqual(detail.frame.height, detailHeight, accuracy: 0.5, id)
            }

            let ambiguous = Self.ambiguousViews(in: controller.view)
            XCTAssertTrue(ambiguous.isEmpty, "\(id): ambiguous layout in \(ambiguous)")

            let candidateAX = accessibilityDump(of: controller.view)
            assertControlsAreNamed(in: controller.view, "Plugin View")
            XCTAssertTrue(candidateAX.contains(appKitModel.title), id)
            if showsInsertionTarget, let target = appKitModel.insertionTargetLine {
                XCTAssertTrue(candidateAX.contains(target), id)
            }

            let candidateImage = try render(controller.view)
            if hasSpinner {
                let indicators = Self.animatedIndicators(in: controller.view)
                XCTAssertFalse(indicators.isEmpty, id)
                for indicator in indicators {
                    XCTAssertTrue(controller.view.bounds.contains(indicator.frame), id)
                    Self.mask(indicator.frame.insetBy(dx: -1, dy: -1), in: candidateImage)
                }
            }

            if let existing = live {
                existing.window.appearance = mode
                existing.window.setContentSize(candidateSize)
                existing.controller.view.layoutSubtreeIfNeeded()
                let flipped = try render(existing.controller.view)
                if hasSpinner {
                    for indicator in Self.animatedIndicators(in: existing.controller.view) {
                        Self.mask(indicator.frame.insetBy(dx: -1, dy: -1), in: flipped)
                    }
                }
                let liveDiff = try BoardPixelDifference(candidateImage, flipped)
                XCTAssertTrue(liveDiff.passes, "\(name)/live-flip: \(liveDiff.changedRatio), \(liveDiff.largestRegion)")
            } else {
                live = (newWindow, controller, appKitModel, appKitHarness)
            }
        }
    }

    private func makeModel(view: JSONValue, showsInsertionTarget: Bool,
                           configure: (PluginViewHarness, PluginViewModel) -> Void) throws -> (PluginViewHarness, PluginViewModel) {
        let tracker = showsInsertionTarget ? InsertionTargetTracker(environment: .init(
            frontmost: { InsertionTargetApp(processIdentifier: 99, bundleIdentifier: "com.apple.Notes", launchDate: nil, name: "Notes") },
            ownProcessIdentifier: 1,
            focusedElement: { _ in nil },
            isRunning: { _ in true },
            observeActivation: { _ in NSObject() }
        )) : nil
        let harness = try PluginViewHarness(insertionTargets: tracker, declaresHostOperations: showsInsertionTarget)
        try harness.present(view)
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        configure(harness, model)
        return (harness, model)
    }

    private func mount(_ view: NSView, width: CGFloat, appearance: NSAppearance) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 650),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = view
        return window
    }

    private static func enableAccessibility() {
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
    }

    private static func descendants(in view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { descendants(in: $0) }
    }

    private static func ambiguousViews(in view: NSView) -> [String] {
        // AppKit's private TextKit 2 field editor views manage their own layout.
        if view is NSTextField || view is NSTextView { return [] }
        var result = view.hasAmbiguousLayout ? ["\(type(of: view))(\(view.frame))"] : []
        for subview in view.subviews { result.append(contentsOf: ambiguousViews(in: subview)) }
        return result
    }

    /// What turns: a system indicator, or a loading section's dashed circle.
    private static func animatedIndicators(in root: NSView) -> [(frame: NSRect, view: NSView)] {
        func walk(_ view: NSView) -> [NSView] {
            guard !view.isHidden else { return [] }
            if let indicator = view as? NSProgressIndicator, indicator.isIndeterminate { return [indicator] }
            if let loading = view as? PluginViewLoadingView { return [loading.glyph] }
            return view.subviews.flatMap(walk)
        }
        return walk(root).map { view in
            let frame = root.convert(view.bounds, from: view)
            let y = root.isFlipped ? frame.minY : root.bounds.height - frame.maxY
            return (NSRect(x: frame.minX, y: y, width: frame.width, height: frame.height), view)
        }.sorted { $0.frame.minY < $1.frame.minY }
    }

    private static func mask(_ points: NSRect, in image: NSBitmapImageRep) {
        let scale = CGFloat(image.pixelsWide) / image.size.width
        let rect = points.applying(.init(scaleX: scale, y: scale)).integral
        let clipped = rect.intersection(NSRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh))
        guard !clipped.isEmpty else { return }
        var channels = Array(repeating: UInt(0), count: image.samplesPerPixel)
        for y in Int(clipped.minY)..<Int(clipped.maxY) {
            for x in Int(clipped.minX)..<Int(clipped.maxX) {
                image.setPixel(&channels, atX: x, y: y)
            }
        }
    }
}
