import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class PluginWholePageTwinTests: XCTestCase {
    func testPublishedFixtures() throws {
        let previous = NSApplication.shared.appearance
        defer { NSApp.appearance = previous }
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
        for appearance: NSAppearance.Name in [.aqua, .darkAqua] {
            NSApp.appearance = NSAppearance(named: appearance)
            for name in PluginPageTwinFixture.names {
                try compare(name, appearance: appearance)
            }
        }
    }

    private func compare(_ name: String, appearance: NSAppearance.Name) throws {
        let fixture = try PluginPageTwinFixture.model(named: name)
        let width = PluginViewPanelWindow.width
        let fill = PluginPanelFill()
        var naturalSize: NSSize?
        fill.onContentSize = { naturalSize = $0 }
        let controller = PluginPageViewController(model: fixture.model, fill: fill)
        let window = mount(controller.view, width: width, appearance: appearance)
        defer { window.close() }
        controller.view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        let size = try XCTUnwrap(naturalSize, name)
        XCTAssertEqual(size.width, width, name)
        XCTAssertGreaterThan(size.height, 0, name)
        window.setContentSize(size)
        controller.view.layoutSubtreeIfNeeded()
        let dump = accessibilityDump(of: controller.view)
        assertControlsAreNamed(in: controller.view, name)
        XCTAssertTrue(dump.contains(fixture.model.title), name)
        for indicator in animatedIndicators(in: controller.view) {
            XCTAssertTrue(controller.view.bounds.contains(indicator.frame), name)
            XCTAssertGreaterThan(indicator.frame.height, 0, name)
        }
    }

    private func mount(_ view: NSView, width: CGFloat, appearance: NSAppearance.Name) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 650),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = view
        return window
    }

    private func animatedIndicators(in root: NSView) -> [(frame: NSRect, view: NSProgressIndicator)] {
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

}
