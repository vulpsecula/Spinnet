import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class SettingsPageKitBehaviorTests: XCTestCase {
    func testDividerReservesOnePixelWhenMovingBetweenScreens() {
        let window = DividerTestWindow(contentRect: NSRect(x: 0, y: 0, width: 208, height: 24),
                                       styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let divider = SettingsRowDividerView()
        window.contentView?.addSubview(divider)
        for scale: CGFloat in [1, 2, 1] {
            window.displayScale = scale
            divider.viewDidChangeBackingProperties()
            XCTAssertEqual(divider.intrinsicContentSize.height * scale, 1)
        }
    }

    func testGroupHeaderUsesTheDividersPhysicalHeightForLayout() throws {
        let window = DividerTestWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 100),
                                       styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let header = SettingsGroupHeaderView(.clipboardList, title: "Clipboard History")
        window.contentView?.addSubview(header)
        let line = try XCTUnwrap(header.subviews.compactMap { $0 as? SettingsRowDividerView }.first)
        for scale: CGFloat in [1, 2] {
            window.displayScale = scale
            let height = header.contentHeight(forWidth: 680)
            header.frame.size = NSSize(width: 680, height: height)
            header.layoutSubtreeIfNeeded()
            XCTAssertEqual(line.frame.height * scale, 1)
            XCTAssertEqual(line.frame.maxY, height)
            XCTAssertEqual(height, 68 + 1 / scale)
        }
    }

    func testClipboardCardRemeasuresDividersWhenMovingBetweenScreens() throws {
        let fixture = try makePrivacyPageFixture()
        fixture.clipboard.collectionEnabled = true
        let window = DividerTestWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 300),
                                       styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let card = ClipboardHistoryCardView(model: fixture.clipboard)
        card.translatesAutoresizingMaskIntoConstraints = false
        let content = try XCTUnwrap(window.contentView)
        content.addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            card.topAnchor.constraint(equalTo: content.topAnchor)
        ])
        for scale: CGFloat in [1, 2, 1] {
            window.displayScale = scale
            card.viewDidChangeBackingProperties()
            content.layoutSubtreeIfNeeded()
            let height = card.contentHeight(forWidth: 680)
            XCTAssertEqual(height * scale, (height * scale).rounded())
            XCTAssertEqual(card.frame.height, height)
        }
    }

    func testStageGlassRedrawsAfterScrolling() throws {
        let fixture = makeStage()
        defer { fixture.window.close() }
        let scroll = NSScrollView(frame: NSRect(x: 230, y: 60, width: 220, height: 240))
        scroll.drawsBackground = false
        let document = HostView()
        document.frame = NSRect(x: 0, y: 0, width: 220, height: 430)
        scroll.documentView = document
        fixture.stage.addSubview(scroll)
        let glass = addGlass(to: document, at: NSPoint(x: 0, y: 150))
        fixture.stage.layoutSubtreeIfNeeded()
        let before = try glassPixels(glass, in: fixture.stage)
        glass.needsDisplay = false
        XCTAssertFalse(glass.needsLayout)

        scroll.contentView.scroll(to: NSPoint(x: 0, y: 120))
        scroll.reflectScrolledClipView(scroll.contentView)
        XCTAssertEqual(scroll.contentView.bounds.minY, 120)
        try assertRedrawn(glass, before: before, stage: fixture.stage, expectedOrigin: NSPoint(x: 230, y: 90))
    }

    func testStageGlassRedrawsAfterAncestorStackMoves() throws {
        let fixture = makeStage()
        defer { fixture.window.close() }
        let cell = HostView()
        let glass = addGlass(to: cell, at: .zero)
        let stack = NSStackView(views: [cell])
        stack.edgeInsets = NSEdgeInsets()
        cell.widthAnchor.constraint(equalToConstant: glass.frame.width).isActive = true
        cell.heightAnchor.constraint(equalToConstant: glass.frame.height).isActive = true
        fixture.stage.addSubview(stack)
        stack.frame = NSRect(x: 60, y: 50, width: glass.frame.width, height: glass.frame.height)
        fixture.stage.layoutSubtreeIfNeeded()
        let before = try glassPixels(glass, in: fixture.stage)
        glass.needsDisplay = false
        XCTAssertFalse(glass.needsLayout)

        stack.setFrameOrigin(NSPoint(x: 280, y: 180))
        try assertRedrawn(glass, before: before, stage: fixture.stage, expectedOrigin: NSPoint(x: 280, y: 180))
    }

    func testPopUpSelectionCallsBackOnlyForAChangedItem() throws {
        var selections: [Int] = []
        let button = makePopUp { selections.append($0) }
        let menu = try XCTUnwrap(button.selectionMenu())
        try choose(itemAt: 0, in: menu)
        XCTAssertEqual(selections, [])

        try choose(itemAt: 2, in: menu)
        XCTAssertEqual(selections, [2])
        XCTAssertEqual(button.selectedIndex, 2)
        XCTAssertEqual(button.accessibilityValue() as? String, "Dark")
        try choose(itemAt: 2, in: menu)
        XCTAssertEqual(selections, [2])
    }

    func testPopUpTicksCurrentItem() throws {
        let button = makePopUp()
        XCTAssertEqual(try XCTUnwrap(button.selectionMenu()).items.map(\.state), [.on, .off, .off])
        button.selectedIndex = 1
        button.shownTitle = { _ in "Overridden title" }
        let menu = try XCTUnwrap(button.selectionMenu())
        XCTAssertEqual(menu.items.map(\.state), [.off, .on, .off])
        XCTAssertEqual(menu.items.map(\.title), ["System", "Light", "Dark"])
        XCTAssertEqual(button.accessibilityValue() as? String, "Overridden title")
    }

    func testDisabledPopUpDoesNotOpenOrSelectAnItem() throws {
        let fixture = makeStage()
        defer { fixture.window.close() }
        var selections: [Int] = []
        let button = makePopUp { selections.append($0) }
        fixture.stage.addSubview(button)
        button.setFrameSize(button.intrinsicContentSize)
        let menu = try XCTUnwrap(button.selectionMenu())
        button.isEnabled = false
        XCTAssertNil(button.selectionMenu())
        XCTAssertFalse(button.accessibilityPerformPress())
        XCTAssertFalse(button.accessibilityPerformShowMenu())
        button.performClick(nil)
        try choose(itemAt: 1, in: menu)
        XCTAssertEqual(selections, [])
        XCTAssertEqual(button.selectedIndex, 0)
    }

    func testCardRowHugsItsContentVertically() throws {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 300),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let content = HostView()
        window.contentView = content
        let row = SettingsCardRowView(title: "Appearance", detail: "Follows the system.", control: makePopUp())
        row.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            row.topAnchor.constraint(equalTo: content.topAnchor)
        ])
        content.layoutSubtreeIfNeeded()
        XCTAssertFalse(row.hasAmbiguousLayout)
        XCTAssertEqual(row.frame.height, 12 + row.textView.fittingSize.height + 12)
    }

    private func makeStage() -> (window: NSWindow, stage: HostView) {
        let rect = NSRect(x: 0, y: 0, width: 600, height: 400)
        let window = HostWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        let stage = PlacementTestCanvas()
        window.contentView = stage
        // Let the glass cross an edge as it moves, so the change is visible
        // even when the stage poster cannot be decoded in the sandbox.
        let wallpaper = SettingsStageView(soft: true)
        wallpaper.frame = NSRect(x: 0, y: 0, width: 360, height: 250)
        stage.addSubview(wallpaper)
        stage.updateHostEnvironment {
            $0.settingsStage = SettingsStageInfo(size: wallpaper.bounds.size, soft: true)
            $0.settingsStageSpace = wallpaper
        }
        return (window, stage)
    }

    private func addGlass(to parent: NSView, at origin: NSPoint) -> StageGlassView {
        let glass = StageGlassView(cornerRadius: 18, veil: 0.74, blur: 30, saturation: 1.7)
        parent.addSubview(glass)
        glass.frame = NSRect(origin: origin, size: NSSize(width: 220, height: 88))
        return glass
    }

    private func assertRedrawn(_ glass: StageGlassView, before: Data, stage: HostView,
                               expectedOrigin: NSPoint) throws {
        XCTAssertTrue(glass.needsDisplay || glass.needsLayout, "Placement must invalidate the glass")
        stage.layoutSubtreeIfNeeded()
        let after = try glassPixels(glass, in: stage)
        XCTAssertNotEqual(after, before)

        let fixture = makeStage()
        defer { fixture.window.close() }
        let reference = addGlass(to: fixture.stage, at: expectedOrigin)
        fixture.stage.layoutSubtreeIfNeeded()
        XCTAssertEqual(after, try glassPixels(reference, in: fixture.stage))
    }

    private func glassPixels(_ glass: StageGlassView, in stage: HostView) throws -> Data {
        let image = try XCTUnwrap(render(stage).cgImage)
        let scale = CGFloat(image.width) / stage.bounds.width
        let rect = glass.convert(glass.bounds, to: stage).applying(CGAffineTransform(scaleX: scale, y: scale))
        let crop = try XCTUnwrap(image.cropping(to: rect))
        return try XCTUnwrap(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
    }

    private func makePopUp(onSelect: @escaping (Int) -> Void = { _ in }) -> SettingsCapsulePopUpButton {
        SettingsCapsulePopUpButton(label: "Colour Scheme", titles: ["System", "Light", "Dark"],
                                   selectedIndex: 0, onSelect: onSelect)
    }

    private func choose(itemAt index: Int, in menu: NSMenu) throws {
        let item = try XCTUnwrap(menu.item(at: index))
        let action = try XCTUnwrap(item.action)
        XCTAssertTrue(NSApp.sendAction(action, to: item.target, from: item))
    }
}

private final class DividerTestWindow: HostWindow {
    var displayScale: CGFloat = 1
    override var backingScaleFactor: CGFloat { displayScale }
}

private final class PlacementTestCanvas: HostView {
    override func draw(_ dirtyRect: NSRect) {
        HostStyle.rgb(0x46638A).setFill()
        bounds.fill()
    }
}
