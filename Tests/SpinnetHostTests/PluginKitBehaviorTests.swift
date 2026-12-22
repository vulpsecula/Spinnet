import AppKit
import SpinnetCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class PluginKitBehaviorTests: XCTestCase {
    func testFieldBoxUpdatesLayersAndKeepsTheFieldEditor() throws {
        let group = HostView()
        let box = PluginFieldBoxView()
        let field = NSTextField(string: "Search here")
        group.addSubview(box)
        group.addSubview(field)
        box.frame = NSRect(x: 10, y: 10, width: 200, height: 30)
        field.frame = box.frame.insetBy(dx: 6, dy: 4)
        let window = mount(group, size: NSSize(width: 230, height: 50))
        defer { window.close() }

        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor())
        let selection = NSRange(location: 1, length: 3)
        editor.selectedRange = selection
        let layer = try XCTUnwrap(box.layer)
        let ringView = try XCTUnwrap(group.subviews.first)
        let ring = try XCTUnwrap(ringView.layer?.sublayers?.first as? CAShapeLayer)
        let oldFill = layer.backgroundColor
        let oldRing = ring.strokeColor

        box.focused = true
        box.accent = .teal
        window.contentView?.layoutSubtreeIfNeeded()

        XCTAssertNotEqual(layer.backgroundColor, oldFill)
        XCTAssertNotEqual(ring.strokeColor, oldRing)
        XCTAssertEqual(ring.opacity, 1)
        XCTAssertEqual(ringView.frame, box.frame.insetBy(dx: -4.5, dy: -4.5))
        XCTAssertNotNil(layer.animation(forKey: "backgroundColor"))
        XCTAssertNotNil(ring.animation(forKey: "opacity"))
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(editor.selectedRange, selection)
        box.focused = false
        XCTAssertEqual(ring.opacity, 0)
    }

    func testActionButtonClickFiresOnce() throws {
        var presses = 0
        let button = PluginActionButton(title: "Insert", target: "Notes", shortcutChip: "⌘1") { presses += 1 }
        let window = mount(button, size: button.intrinsicContentSize)
        defer { window.close() }
        button.performClick(nil)
        XCTAssertEqual(presses, 1)
    }

    func testActionButtonShortcutsInKeyWindow() throws {
        var defaultPresses = 0
        var shortcutPresses = 0
        let primary = PluginActionButton(title: "Insert", prominent: true) { defaultPresses += 1 }
        let secondary = PluginActionButton(title: "Copy", shortcutChip: "⌘1") { shortcutPresses += 1 }
        primary.shortcut = ("\r", [])
        secondary.shortcut = ("1", .command)
        let group = HostView()
        group.addSubview(primary)
        group.addSubview(secondary)
        primary.frame.size = primary.intrinsicContentSize
        secondary.frame = NSRect(origin: NSPoint(x: primary.frame.maxX + 6, y: 0),
                                 size: secondary.intrinsicContentSize)
        let window = mount(group, size: NSSize(width: 250, height: 40))
        defer { window.close() }
        window.makeKeyAndOrderFront(nil)
        XCTAssertTrue(window.isKeyWindow)

        window.sendEvent(try key("\r", code: 36, window: window))
        window.sendEvent(try key("1", code: 18, modifiers: .command, window: window))
        XCTAssertEqual(defaultPresses, 1)
        XCTAssertEqual(shortcutPresses, 1)

        secondary.shortcut = nil
        window.sendEvent(try key("1", code: 18, modifiers: .command, window: window))
        XCTAssertEqual(shortcutPresses, 1)
    }

    func testMarkdownPreservesLinksAndSupportsSelection() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com"))
        let runs: [PluginViewMarkdown.Inline] = [.text("Read ", []), .link("the site", url, [.italic])]
        let string = PluginViewMarkdown.attributedString(runs, font: .systemFont(ofSize: 13), color: .labelColor)
        XCTAssertEqual(string.attribute(.link, at: 5, effectiveRange: nil) as? URL, url)

        let markdown = PluginMarkdownTextView(blocks: [.paragraph(runs)])
        let window = mount(markdown, size: NSSize(width: 200, height: 40))
        defer { window.close() }
        var opened: [URL] = []
        markdown.updateHostEnvironment { $0.pluginOpenURL = { opened.append($0) } }
        let link = try XCTUnwrap(accessibleLink(in: markdown))
        XCTAssertTrue(link.accessibilityPerformPress())
        XCTAssertEqual(opened, [url])

        let field = try XCTUnwrap(textField(in: markdown))
        XCTAssertTrue(field.isSelectable)
        field.selectText(nil)
        let editor = try XCTUnwrap(field.currentEditor())
        editor.selectedRange = NSRange(location: 5, length: 8)
        XCTAssertEqual((editor.string as NSString?)?.substring(with: editor.selectedRange), "the site")
    }

    func testMarkdownLinkOpensOnClickAndPlainTextDoesNot() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com"))
        let markdown = PluginMarkdownTextView(blocks: [.paragraph([.text("Read more at ", []), .link("the site", url, [])])])
        let window = mount(markdown, size: NSSize(width: 240, height: 40))
        defer { window.close() }
        var opened: [URL] = []
        markdown.updateHostEnvironment { $0.pluginOpenURL = { opened.append($0) } }
        let link = try XCTUnwrap(accessibleLink(in: markdown))
        let linkFrame = window.convertFromScreen(link.accessibilityFrame())
        XCTAssertGreaterThan(linkFrame.width, 0)

        func click(at point: NSPoint) throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: type == .leftMouseDown ? 1 : 0)))
            }
        }
        // "Read" is plain text: a click there selects, it opens nothing.
        try click(at: NSPoint(x: markdown.frame.minX + 6, y: linkFrame.midY))
        XCTAssertEqual(opened, [])
        try click(at: NSPoint(x: linkFrame.midX, y: linkFrame.midY))
        XCTAssertEqual(opened, [url])
    }

    func testFlowReflowsAfterOneLayoutWhenItsWidthChanges() throws {
        let (flow, views) = makeFlow()
        let window = mountFlow(flow, width: 180)
        defer { window.close() }
        XCTAssertEqual(flow.frame.height, 20)
        XCTAssertEqual(views.map { $0.frame.minY }, [0, 0, 0])

        let width = try XCTUnwrap(flow.constraints.first { $0.firstAttribute == .width })
        width.constant = 115
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(flow.frame.height, 46, "content \(String(describing: window.contentView?.frame)), flow \(flow.frame)")
        XCTAssertEqual(views.map { $0.frame.minY }, [0, 0, 26])
    }

    func testFlowReflowsAfterOneLayoutWhenAChildGrows() {
        let (flow, views) = makeFlow()
        let window = mountFlow(flow, width: 180)
        defer { window.close() }
        XCTAssertEqual(flow.frame.height, 20)
        views[0].naturalWidth = 110
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(flow.frame.height, 46, "content \(String(describing: window.contentView?.frame)), flow \(flow.frame)")
        XCTAssertEqual(views.map { $0.frame.minY }, [0, 0, 26])

        flow.removeArrangedSubview(views[0])
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(flow.frame.height, 20)
        XCTAssertEqual(flow.arrangedSubviews, Array(views.dropFirst()))
    }

    private func makeFlow() -> (HostFlowView, [FlowItem]) {
        let flow = HostFlowView()
        let views = (0..<3).map { _ in FlowItem() }
        for view in views { flow.addArrangedSubview(view) }
        return (flow, views)
    }

    private func mountFlow(_ flow: HostFlowView, width: CGFloat) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 170),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = window.contentView!
        flow.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(flow)
        NSLayoutConstraint.activate([
            flow.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            flow.widthAnchor.constraint(equalToConstant: width),
            flow.topAnchor.constraint(equalTo: content.topAnchor)
        ])
        content.layoutSubtreeIfNeeded()
        return window
    }

    private func mount(_ view: NSView, size: NSSize) -> NSWindow {
        let window = makeWindow()
        window.contentView?.addSubview(view)
        view.frame = NSRect(origin: NSPoint(x: 15, y: 15), size: size)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func makeWindow() -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 260),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    private func key(_ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags = [],
                     window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, characters: characters,
                                      charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    private func accessibleLink(in view: NSView) -> NSAccessibilityElement? {
        let links = (view.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
        return links.first { $0.accessibilityRole() == .link }
            ?? view.subviews.lazy.compactMap { self.accessibleLink(in: $0) }.first
    }

    private func textField(in view: NSView) -> NSTextField? {
        (view as? NSTextField) ?? view.subviews.lazy.compactMap { self.textField(in: $0) }.first
    }
}

private final class FlowItem: NSView {
    var naturalWidth: CGFloat = 50 { didSet { invalidateIntrinsicContentSize() } }
    override var intrinsicContentSize: NSSize { NSSize(width: naturalWidth, height: 20) }
}
