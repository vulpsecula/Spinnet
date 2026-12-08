import AppKit
import SpinnetCore
import SpinnetTestSupport
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginPageControllerTests: XCTestCase {
    func testMinimumHeightMatchesSwiftUIAndFillRetainsComponents() throws {
        for name in PluginPageTwinFixture.names {
            let fixture = try PluginPageTwinFixture.model(named: name)
            let originalFixture = try PluginPageTwinFixture.model(named: name)
            var originalMinimum: CGFloat = 0
            let original = NSHostingView(rootView: PluginPageContent(model: originalFixture.model)
                .fixedSize().onPreferenceChange(PluginPanelMinimumHeightKey.self) { originalMinimum = $0 })
            let oldWindow = window(containing: original)
            defer { oldWindow.close() }
            original.layoutSubtreeIfNeeded()
            settle()
            original.layoutSubtreeIfNeeded()
            settle()

            let fill = PluginPanelFill()
            var natural: NSSize?
            var minimum: CGFloat?
            fill.onContentSize = { natural = $0 }
            fill.onMinimumHeight = { minimum = $0 }
            let native = PluginPageViewController(model: fixture.model, fill: fill)
            let newWindow = window(containing: native.view)
            defer { newWindow.close() }
            native.view.layoutSubtreeIfNeeded()
            settle()
            XCTAssertGreaterThan(originalMinimum, 0, name)
            XCTAssertEqual(try XCTUnwrap(minimum), originalMinimum, accuracy: 0.5, name)
            let components = descendants(native.view).compactMap { $0 as? PageComponentContentView }
            XCTAssertFalse(descendants(native.view).contains { ($0 as? NSHostingView<PluginPageContent>) != nil })
            let openSize = try XCTUnwrap(natural)
            XCTAssertEqual(openSize.width, 440, name)
            natural = nil
            fill.fillsPanel = true
            newWindow.setContentSize(NSSize(width: 620, height: 640))
            settle()
            native.view.layoutSubtreeIfNeeded()
            XCTAssertNil(natural, name)
            XCTAssertEqual(descendants(native.view).compactMap { ($0 as? PageComponentContentView).map(ObjectIdentifier.init) },
                           components.map(ObjectIdentifier.init), name)
            let page = try XCTUnwrap(descendants(native.view).compactMap { $0 as? PluginPageView }.first)
            XCTAssertEqual(page.frame.size, native.view.bounds.size, name)
        }
    }

    func testCancelButtonSendsOneActionAndPreservesIndeterminateBar() throws {
        let (harness, model) = try PluginPageTwinFixture.model(named: "progress")
        let page = PluginPageView(model: model, fill: PluginPanelFill())
        let window = window(containing: page)
        defer { window.close() }
        let progress = try XCTUnwrap(descendants(page).compactMap { $0 as? PageProgressComponentView }.first)
        let indicator = progress.indicator
        XCTAssertTrue(indicator.isIndeterminate)
        let cancel = try XCTUnwrap(descendants(progress).compactMap { $0 as? NSButton }.first)
        cancel.performClick(nil)
        cancel.performClick(nil)
        XCTAssertEqual(harness.events.filter {
            if case .pageActionChosen(_, "cancel", _, _) = $0.event { return true }
            return false
        }.count, 1)
        let url = TestRepository.root.appendingPathComponent("PluginAPI/fixtures/pages/answers/brew-task-cancelling.json")
        let answer = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        guard case .object(let fields) = answer else { return XCTFail("Missing page in answer") }
        try harness.answer(try XCTUnwrap(fields["page"]))
        settle()
        XCTAssertTrue(descendants(page).contains { $0 === indicator })
        XCTAssertTrue(indicator.isIndeterminate)
        XCTAssertFalse(cancel.isEnabled)
    }

    func testMarkdownLinkAndAnnouncementsUseThePageModel() throws {
        let harness = try PageHarness()
        let json = try JSONDecoder().decode(JSONValue.self, from: Data("""
        {"id":"links","title":"Links","content":[
          {"kind":"text","id":"help","text":"[Guide](https://example.com)"},
          {"kind":"actions","id":"buttons","actions":[{"id":"refresh","title":"Refresh"}]}
        ]}
        """.utf8))
        try harness.open(json)
        let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
        var announcements: [String] = []
        let fill = PluginPanelFill()
        var sizes: [NSSize] = []
        fill.onContentSize = { sizes.append($0) }
        let page = PluginPageView(model: model, fill: fill) { announcements.append($0) }
        let window = window(containing: page)
        defer { window.close() }
        page.layoutSubtreeIfNeeded()
        let link = try XCTUnwrap(descendants(page).flatMap { $0.accessibilityChildren() ?? [] }
            .compactMap { $0 as? NSAccessibilityElement }.first { $0.accessibilityRole() == .link })
        XCTAssertTrue(link.accessibilityPerformPress())
        XCTAssertEqual(harness.performer.performed.last?.operation.input, .string("https://example.com"))

        let initialSize = try XCTUnwrap(sizes.last)
        let toast = try XCTUnwrap(descendants(page).compactMap { $0 as? PluginFrameToastView }.first)
        model.showToast("Copied")
        settle()
        XCTAssertEqual(toast.text, "Copied")
        XCTAssertEqual(announcements, ["Copied"])
        harness.clock.advance(by: PluginViewModel.toastDuration)
        settle()
        XCTAssertNil(toast.text)
        XCTAssertEqual(announcements, ["Copied"])

        let refresh = try XCTUnwrap(descendants(page).compactMap { $0 as? PluginActionButton }.first)
        refresh.performClick(nil)
        harness.fail(.scriptedActionFailed)
        settle()
        XCTAssertEqual(announcements.last, model.error?.message)
        XCTAssertEqual(announcements.count, 2)
        page.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(try XCTUnwrap(sizes.last).height, initialSize.height)
    }

    func testToastUsesSettleToFadeInAndOut() throws {
        let toast = PluginFrameToastView()
        let window = window(containing: toast)
        defer { window.close() }
        let chip = try XCTUnwrap(toast.subviews.first)
        toast.update("Copied", animated: true)
        let fadeIn = try XCTUnwrap(chip.layer?.animation(forKey: "visibility") as? CABasicAnimation)
        XCTAssertEqual((fadeIn.fromValue as? NSNumber)?.doubleValue, 0)
        XCTAssertEqual((fadeIn.toValue as? NSNumber)?.doubleValue, 1)
        XCTAssertEqual(type(of: fadeIn) == CASpringAnimation.self, !HostStyle.reduceMotion)
        XCTAssertEqual(chip.layer?.animation(forKey: "scale") != nil, !HostStyle.reduceMotion)
        toast.update(nil, animated: true)
        let fadeOut = try XCTUnwrap(chip.layer?.animation(forKey: "visibility") as? CABasicAnimation)
        XCTAssertEqual((fadeOut.toValue as? NSNumber)?.doubleValue, 0)
        XCTAssertFalse(chip.isAccessibilityElement())
    }

    func testBusyLineHonoursReduceMotion() {
        for reduced in [false, true] {
            let line = PluginFrameBusyLineView(reduceMotion: { reduced })
            line.frame = NSRect(x: 0, y: 0, width: 440, height: 2)
            line.update(isBusy: true, label: "Working")
            line.layoutSubtreeIfNeeded()
            XCTAssertEqual(line.intrinsicContentSize.height, 2)
            XCTAssertEqual(line.accessibilityLabel(), "Working")
            let sweep = line.layer?.sublayers?.first?.sublayers?.first
            let animation = sweep?.animation(forKey: "sweep") as? CABasicAnimation
            XCTAssertEqual(animation != nil, !reduced)
            if !reduced { XCTAssertEqual(animation?.duration, 1.1) }
            line.update(isBusy: false)
            XCTAssertNil(sweep?.animation(forKey: "sweep"))
            XCTAssertFalse(line.isAccessibilityElement())
        }
    }

    private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }

    private func window(containing view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 540),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        return window
    }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.04)) }
}
