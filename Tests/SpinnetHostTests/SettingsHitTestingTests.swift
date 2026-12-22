import AppKit
import XCTest
@testable import SpinnetHost

/// Glass on the Settings stage draws the whole stage and clips it to its
/// shape; clipping does not limit hit-testing, so an unguarded glass took
/// every click meant for the controls laid out before it (Zeke, round 2 of
/// the #115 review). Every control on every page must take a click at its
/// centre.
final class SettingsHitTestingTests: XCTestCase {
    func testEveryControlTakesClicksOnEveryPage() throws {
        let controller = try makeController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let content = try XCTUnwrap(window.contentView)
        window.orderFrontRegardless()
        var checked = 0
        for page in SettingsPage.allCases {
            controller.select(page: page)
            content.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            var controls: [NSView] = []
            func collect(_ view: NSView) {
                // A disabled control rightly takes no clicks, nor does an
                // overlay scroller while it is faded out.
                // A Plugin card's ⋯ button takes clicks only once hovering shows it.
                let hiddenMore = (view as? PluginLibraryMoreButton)?.content.alphaValue == 0
                let displayLabel = (view as? NSTextField).map { !$0.isEditable && !$0.isSelectable } ?? false
                if !view.isHiddenOrHasHiddenAncestor, (view as? NSControl)?.isEnabled ?? true, !displayLabel,
                   !(view is NSScroller), !hiddenMore,
                   view is NSControl || view is RadialMenuView {
                    controls.append(view)
                }
                view.subviews.forEach(collect)
            }
            collect(content)
            checked += controls.count
            for control in controls {
                let frame = control.convert(control.bounds, to: content)
                guard content.bounds.contains(CGPoint(x: frame.midX, y: frame.midY)), frame.width > 2 else { continue }
                let hit = content.hitTest(CGPoint(x: frame.midX, y: frame.midY))
                XCTAssertTrue(hit.map { $0 === control || $0.isDescendant(of: control) || ($0 is NSControl && control.isDescendant(of: $0)) } ?? false,
                              "\(page): \(type(of: control)) at \(frame) is covered by \(hit.map { String(describing: type(of: $0)) } ?? "nothing")")
            }
        }
        XCTAssertGreaterThan(checked, 5, "The pages have controls to check")
    }
}
