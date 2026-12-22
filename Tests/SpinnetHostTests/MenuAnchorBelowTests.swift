import AppKit
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

@MainActor
final class MenuAnchorBelowTests: XCTestCase {
    /// The App switcher opened its menu over itself: NSButton is flipped,
    /// so `bounds.minY - 6` was above it. A menu starts under its control
    /// whichever way the control is flipped.
    func testAMenuStartsUnderItsControlFlippedOrNot() {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let button = NSButton(frame: NSRect(x: 20, y: 120, width: 140, height: 28))
        let plain = NSView(frame: NSRect(x: 20, y: 60, width: 140, height: 28))
        XCTAssertTrue(button.isFlipped)
        XCTAssertFalse(plain.isFlipped)
        for view in [button, plain] {
            window.contentView?.addSubview(view)
            let foot = view.convert(view.bounds, to: nil).minY
            let anchor = view.convert(view.menuAnchorBelow, to: nil)
            XCTAssertEqual(anchor.y, foot - 4, accuracy: 0.001, "\(type(of: view))")
            XCTAssertEqual(anchor.x, view.frame.minX, accuracy: 0.001)
        }
    }

    /// Every menu a Host control opens goes through popUpMenuBelow, so none
    /// works out its own anchor again.
    func testHostControlsOpenMenusOnlyThroughTheHelper() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/SpinnetHost")
        let allowed: Set<String> = ["NSView+MenuBelow.swift", "PluginLibraryRowView.swift", "MenuPresentationController.swift"]
        var offenders: [String] = []
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let url = files?.nextObject() as? URL {
            guard url.pathExtension == "swift", !allowed.contains(url.lastPathComponent) else { continue }
            if try String(contentsOf: url, encoding: .utf8).contains("popUp(positioning:") {
                offenders.append(url.lastPathComponent)
            }
        }
        XCTAssertEqual(offenders, [], "Open a control's menu with popUpMenuBelow(_:), which places it under the control")
    }
}
