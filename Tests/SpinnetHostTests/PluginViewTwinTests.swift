import AppKit
import SpinnetCore
import SwiftUI
import XCTest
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
        try compareWholeView("plugin-view/form-all-kinds", view: view, expectedAXDiff: [
            "Extra AXPopUpButton name=\"Tone\" value=\"Warm\"",
            "Missing AXPopUpButton name=\"Tone, Tone\" value=\"Warm\""
        ])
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
            try twin("plugin-view/field/\(entry.name)", width: 412, margin: 12) {
                let field = PluginViewTextFieldBoxView(text: "hello", onChange: { _ in }, onSubmit: {})
                field.update(title: "Expression", placeholder: "Enter expression", text: "hello",
                             status: entry.status, accent: entry.accent)
                field.overrideFocused = entry.focused
                return field
            } swiftUI: {
                VStack(alignment: .leading, spacing: 3) {
                    TextField("Enter expression", text: .constant("hello"))
                        .textFieldStyle(.plain)
                        .accessibilityLabel("Expression")
                        .accessibilityHint(entry.status ?? "")
                    if let status = entry.status {
                        Text(status)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(entry.accent.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.secondary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background { PluginFieldBox(accent: entry.accent, focused: entry.focused) }
            }
        }
    }

    // MARK: - Detail

    func testDetailMarkdownAndOneSectionTwin() throws {
        let markdown = "Read **bold**, *italic*, and `code` at [the docs](https://example.com).\n```\nlet answer = 42\n```"
        let view = PluginViewHarness.detail(sections: [
            .object(["id": .string("doc"), "title": .string("Overview"), "text": .string(markdown)])
        ])
        try compareWholeView("plugin-view/detail-markdown", view: view, expectedAXDiff: [
            "Extra AXLink name=\"the docs\"",
            "Missing AXLink name=\"the docs\" disabled"
        ])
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
        try compareWholeView("plugin-view/board-form", view: view, panelRoot: true)
    }

    // MARK: - Helpers

    private func compareWholeView(_ name: String, view: JSONValue, showsInsertionTarget: Bool = false,
                                  hasSpinner: Bool = false, reduceMotion: Bool = false, panelRoot: Bool = false,
                                  detailHeight: CGFloat? = nil, expectedAXDiff: [String] = [],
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
            let (swiftHarness, swiftModel) = try makeModel(view: view, showsInsertionTarget: showsInsertionTarget, configure: configure)
            let (appKitHarness, appKitModel) = try makeModel(view: view, showsInsertionTarget: showsInsertionTarget, configure: configure)
            _ = swiftHarness

            let width = PluginViewPanelWindow.width
            let fill = PluginPanelFill()
            var candidateSize = NSSize.zero
            var candidateMinimum: CGFloat = 0
            fill.onContentSize = { candidateSize = $0 }
            fill.onMinimumHeight = { candidateMinimum = $0 }
            let controller = PluginViewViewController(model: appKitModel, fill: fill)
            let referenceFill = PluginPanelFill()
            var reportedReferenceSize = NSSize.zero
            var referenceMinimum: CGFloat = 0
            referenceFill.onContentSize = { reportedReferenceSize = $0 }
            referenceFill.onMinimumHeight = { referenceMinimum = $0 }
            let original = NSHostingView(rootView: referenceView(model: swiftModel, width: width,
                                                                 fill: referenceFill, panelRoot: panelRoot))

            let oldWindow = mount(original, width: width, appearance: mode)
            let newWindow = mount(controller.view, width: width, appearance: mode)
            defer {
                oldWindow.close()
                if live?.window !== newWindow { newWindow.close() }
            }

            for root in [original, controller.view] { root.layoutSubtreeIfNeeded() }
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            for root in [original, controller.view] { root.layoutSubtreeIfNeeded() }

            var referenceSize = reportedReferenceSize
            XCTAssertGreaterThan(referenceSize.height, 0, name)
            referenceSize.height = original.pixelRounded(referenceSize.height, .up)
            let id = "\(name)/\(appearance == .aqua ? "light" : "dark")"
            XCTAssertEqual(candidateMinimum, referenceMinimum, accuracy: 0.5, id)
            let delta = NSSize(width: abs(referenceSize.width - candidateSize.width),
                               height: abs(referenceSize.height - candidateSize.height))
            XCTAssertLessThanOrEqual(delta.width, 0.5, "\(id): \(referenceSize) vs \(candidateSize)")
            XCTAssertLessThanOrEqual(delta.height, 0.5, "\(id): \(referenceSize) vs \(candidateSize)")

            for window in [oldWindow, newWindow] {
                window.setContentSize(referenceSize)
                window.contentView?.layoutSubtreeIfNeeded()
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.04))

            if let detailHeight {
                let detail = try XCTUnwrap(Self.descendants(in: controller.view).compactMap { $0 as? PluginViewDetailView }.first)
                XCTAssertEqual(detail.frame.height, detailHeight, accuracy: 0.5, id)
            }

            let ambiguous = Self.ambiguousViews(in: controller.view)
            XCTAssertTrue(ambiguous.isEmpty, "\(id): ambiguous layout in \(ambiguous)")

            let referenceImage = try render(original)
            let candidateImage = try render(controller.view)
            if hasSpinner {
                let originalIndicators = Self.animatedIndicators(in: original)
                let candidateIndicators = Self.animatedIndicators(in: controller.view)
                XCTAssertEqual(originalIndicators.count, candidateIndicators.count, id)
                for (left, right) in zip(originalIndicators, candidateIndicators) {
                    XCTAssertEqual(left.frame.midX, right.frame.midX, accuracy: 1, id)
                    XCTAssertEqual(left.frame.midY, right.frame.midY, accuracy: 1, id)
                    XCTAssertEqual(left.frame.width, right.frame.width, accuracy: 1, id)
                    XCTAssertEqual(left.frame.height, right.frame.height, accuracy: 1, id)
                    let rect = left.frame.union(right.frame).insetBy(dx: -1, dy: -1)
                    Self.mask(rect, in: referenceImage)
                    Self.mask(rect, in: candidateImage)
                }
            }

            let pixels = try BoardPixelDifference(referenceImage, candidateImage)
            let metrics = String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt\n",
                                 id, delta.width, delta.height, pixels.changedRatio * 100, pixels.largestRegion)
            FileHandle.standardOutput.write(Data(metrics.utf8))
            if !pixels.passes, let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
                let directory = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let stem = id.replacingOccurrences(of: "/", with: "-")
                for (kind, bitmap) in [("swiftui", referenceImage), ("appkit", candidateImage)] {
                    try bitmap.representation(using: .png, properties: [:])?
                        .write(to: directory.appendingPathComponent("\(stem)-\(kind).png"))
                }
            }
            XCTAssertTrue(pixels.passes, "\(id): \(metrics)")

            let originalAX = accessibilityDump(of: original)
            let candidateAX = accessibilityDump(of: controller.view)
            if let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_AX_DIR"] {
                let directory = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let stem = id.replacingOccurrences(of: "/", with: "-")
                try originalAX.write(to: directory.appendingPathComponent("\(stem)-swiftui.txt"), atomically: true, encoding: .utf8)
                try candidateAX.write(to: directory.appendingPathComponent("\(stem)-appkit.txt"), atomically: true, encoding: .utf8)
            }
            let axDiff = BoardAccessibilityDifference.compare(originalAX, candidateAX)
            XCTAssertEqual(axDiff.sorted(), expectedAXDiff.sorted(), "\(id): \(axDiff.joined(separator: "; "))")

            if let existing = live {
                existing.window.appearance = mode
                existing.window.setContentSize(referenceSize)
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

    @ViewBuilder
    private func referenceView(model: PluginViewModel, width: CGFloat, fill: PluginPanelFill, panelRoot: Bool) -> some View {
        if panelRoot {
            PluginPanelRoot(fill: fill, content: PluginViewContent(model: model))
        } else {
            // Supply the panel width before measuring ideal height, so
            // wrapping controls and the multiline editor get that proposal.
            PluginPanelRoot(fill: fill, content: PluginViewContent(model: model)
                .frame(width: width, alignment: .topLeading))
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
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 650),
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

    private static func animatedIndicators(in root: NSView) -> [(frame: NSRect, view: NSProgressIndicator)] {
        func walk(_ view: NSView) -> [NSProgressIndicator] {
            guard !view.isHidden else { return [] }
            if let indicator = view as? NSProgressIndicator, indicator.isIndeterminate { return [indicator] }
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
