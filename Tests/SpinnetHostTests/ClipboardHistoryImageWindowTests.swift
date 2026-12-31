import AppKit
import Carbon
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class ClipboardHistoryImageWindowTests: XCTestCase {
    private typealias Fixture = ClipboardHistoryTestFixture
    private let screen = NSRect(x: 0, y: 0, width: 1512, height: 944)

    func testAnImageOpensAtItsActualSizeOrInThreeQuartersOfTheScreen() {
        let chrome = ClipboardHistoryImageDetailContentView.chrome
        func shown(_ image: NSSize, in display: NSRect) -> (window: NSRect, scale: CGFloat) {
            let window = ClipboardHistoryDetailWindow.frame(for: image, center: nil, in: display)
            let room = NSSize(width: window.width - chrome.width, height: window.height - chrome.height - HostStyle.titleBarHeight)
            return (window, ClipboardHistoryImageFit.opening(image, in: room).scale(of: image, in: room))
        }
        let medium = shown(NSSize(width: 900, height: 600), in: screen)
        XCTAssertEqual(medium.scale, 1, accuracy: 0.001)
        XCTAssertEqual(medium.window.size, NSSize(width: 916, height: 688))

        let compact = NSRect(x: 0, y: 0, width: 1024, height: 675)
        let fitted = shown(NSSize(width: 900, height: 600), in: compact)
        XCTAssertEqual(fitted.scale, 418.0 / 600, accuracy: 0.001)
        XCTAssertTrue(compact.contains(fitted.window))

        let small = shown(NSSize(width: 32, height: 32), in: screen)
        XCTAssertEqual(small.scale, 1, "a small image is not blown up")
        XCTAssertEqual(small.window.size, NSSize(width: 480, height: 320))

        let large = shown(NSSize(width: 6000, height: 4000), in: screen)
        XCTAssertEqual(large.window.height, screen.height * 0.75, accuracy: 1)
        XCTAssertLessThanOrEqual(large.window.width, screen.width * 0.75)
        XCTAssertGreaterThan(large.scale * 4000, 610)

        let page = shown(NSSize(width: 1000, height: 12_000), in: screen)
        XCTAssertEqual(page.scale, 1, accuracy: 0.001, "a page-long screenshot stays readable and scrolls")
        XCTAssertEqual(page.window.width, 1016)
        XCTAssertEqual(page.window.height, screen.height * 0.75, accuracy: 1)

        for image in [medium, small, large, page] { XCTAssertTrue(screen.contains(image.window)) }
        let corner = ClipboardHistoryDetailWindow.frame(for: NSSize(width: 900, height: 600), center: NSPoint(x: 1500, y: 10), in: screen)
        XCTAssertTrue(screen.contains(corner), "going on to a larger image keeps the window on the screen")
    }

    func testActualSizeIsOneImagePixelPerPointOrPerScreenPixelOfARetinaImage() throws {
        let retina = try image(600, 400, pointWidth: 300), plain = try image(600, 400), print = try image(600, 400, pointWidth: 60)
        XCTAssertEqual(ClipboardHistoryImageFit.actualSize(of: retina, backingScale: 2), NSSize(width: 300, height: 200))
        XCTAssertEqual(ClipboardHistoryImageFit.actualSize(of: retina, backingScale: 1), NSSize(width: 600, height: 400))
        XCTAssertEqual(ClipboardHistoryImageFit.actualSize(of: plain, backingScale: 2), NSSize(width: 600, height: 400))
        XCTAssertEqual(ClipboardHistoryImageFit.actualSize(of: print, backingScale: 2), NSSize(width: 300, height: 200),
                       "a print resolution never makes an image smaller than its pixels")
    }

    func testTheImageFollowsTheWindowUntilTheUserZooms() throws {
        let (fixture, scroll) = try open(image(1200, 800), size: NSSize(width: 616, height: 444))
        defer { fixture.close() }
        XCTAssertEqual(scroll.magnification, 0.5, accuracy: 0.001)
        resize(fixture, to: NSSize(width: 916, height: 644))
        XCTAssertEqual(scroll.magnification, 0.75, accuracy: 0.001, "a larger window shows a larger image")
        scroll.zoomIn()
        let chosen = scroll.magnification
        resize(fixture, to: NSSize(width: 616, height: 444))
        XCTAssertEqual(scroll.magnification, chosen, accuracy: 0.001, "a scale the user chose stays")
    }

    func testALongImageOpensAtItsTop() throws {
        let (fixture, scroll) = try open(image(500, 5000), size: NSSize(width: 516, height: 444))
        defer { fixture.close() }
        XCTAssertEqual(scroll.magnification, 1, accuracy: 0.001)
        XCTAssertEqual(scroll.contentView.bounds.minY, 0, accuracy: 0.5)
        XCTAssertTrue(scroll.contentView.isFlipped)
    }

    func testDoubleClickZoomsInAtThePointerAndBack() throws {
        let (fixture, scroll) = try open(image(1200, 800), size: NSSize(width: 616, height: 444))
        defer { fixture.close() }
        let place = NSPoint(x: 300, y: 200)
        let pointer = scroll.contentView.convert(place, to: nil)
        scroll.mouseDown(with: try mouse(.leftMouseDown, at: pointer, clicks: 2, in: fixture.window))
        Fixture.wait { abs(scroll.magnification - 1) < 0.001 }
        let after = scroll.contentView.convert(pointer, from: nil)
        XCTAssertEqual(after.x, place.x, accuracy: 2)
        XCTAssertEqual(after.y, place.y, accuracy: 2)
        scroll.mouseDown(with: try mouse(.leftMouseDown, at: pointer, clicks: 2, in: fixture.window))
        Fixture.wait { abs(scroll.magnification - 0.5) < 0.001 }
    }

    func testZoomingAgainDuringADoubleClickAnimationUsesTheNewMagnification() throws {
        let (fixture, scroll) = try open(image(1200, 800), size: NSSize(width: 616, height: 444))
        defer { fixture.close() }
        let pointer = scroll.contentView.convert(NSPoint(x: 300, y: 200), to: nil)
        scroll.mouseDown(with: try mouse(.leftMouseDown, at: pointer, clicks: 2, in: fixture.window))
        scroll.zoomIn()
        XCTAssertEqual(scroll.magnification, 1.25, accuracy: 0.001)
        RunLoop.main.run(until: Date().addingTimeInterval(HostMotion.settle.response + 0.1))
        XCTAssertEqual(scroll.magnification, 1.25, accuracy: 0.001)
    }

    func testCommandScrollZoomsAtThePointer() throws {
        let (fixture, scroll) = try open(image(1200, 800), size: NSSize(width: 616, height: 444))
        defer { fixture.close() }
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0))
        event.flags = .maskCommand
        scroll.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: event)))
        XCTAssertGreaterThan(scroll.magnification, 0.5)
        XCTAssertNil(scroll.fit)
    }

    func testDraggingMovesAnImageLargerThanTheWindowAndStopsAtItsEdge() throws {
        let (fixture, scroll) = try open(image(1200, 800), size: NSSize(width: 616, height: 444))
        defer { fixture.close() }
        scroll.show(.actualSize)
        let start = scroll.contentView.bounds.origin
        let press = scroll.convert(NSPoint(x: 300, y: 200), to: nil)
        scroll.mouseDown(with: try mouse(.leftMouseDown, at: press, in: fixture.window))
        scroll.mouseDragged(with: try mouse(.leftMouseDragged, at: NSPoint(x: press.x - 40, y: press.y + 30), in: fixture.window))
        XCTAssertEqual(scroll.contentView.bounds.minX, start.x + 40, accuracy: 1, "the image moves with the pointer")
        XCTAssertEqual(scroll.contentView.bounds.minY, start.y + 30, accuracy: 1)
        scroll.mouseDragged(with: try mouse(.leftMouseDragged, at: NSPoint(x: press.x - 5000, y: press.y), in: fixture.window))
        XCTAssertEqual(scroll.contentView.bounds.maxX, 1200, accuracy: 1)
        scroll.mouseUp(with: try mouse(.leftMouseUp, at: press, in: fixture.window))
    }

    func testAClickOnTheImageMayTakeTheKeyboard() throws {
        let (fixture, scroll) = try open(image(1200, 800), size: NSSize(width: 616, height: 444))
        defer { fixture.close() }
        let middle = NSPoint(x: fixture.content.bounds.midX, y: fixture.content.bounds.midY)
        let hit = try XCTUnwrap(fixture.content.hitTest(fixture.content.convert(middle, to: fixture.content.superview)))
        XCTAssertTrue(hit === scroll)
        XCTAssertTrue(hit.needsPanelToBecomeKey)
        XCTAssertFalse(hit.mouseDownCanMoveWindow, "a drag moves the image, not the window")
    }

    func testArrowsAndTheListGoThroughTheImagesInOneWindow() throws {
        let snapshot = try Fixture.snapshot(kinds: [.image, .text, .image, .image])
        let ids = snapshot.copies.map(\.id)
        let sizes = [NSSize(width: 700, height: 500), .zero, NSSize(width: 900, height: 600), NSSize(width: 520, height: 400)]
        let payloads = try sizes.map { $0 == .zero ? Data() : try png(Int($0.width), Int($0.height)) }
        let controller = ClipboardHistoryWindow(
            pluginID: PluginID("com.example.history"), query: { _ in snapshot },
            restoration: { id in [.init(representations: [.init(format: "public.png", data: payloads[ids.firstIndex(of: id)!])])] },
            turnOnCollection: {}, openPluginSettings: {}, openIgnoredApplications: {},
            entryCount: { 0 }, clearHistory: { $0(nil) }, deleteCopies: { $1(nil) }, notify: { XCTFail($0) })
        let history = try XCTUnwrap(controller.window)
        defer { controller.close() }
        controller.present()
        Fixture.wait { controller.model.snapshot != nil }
        let table = try XCTUnwrap(Fixture.descendants(of: XCTUnwrap(history.contentView)).compactMap { $0 as? ClipboardHistoryTable }.first)
        Fixture.wait { history.firstResponder === table }
        func viewers() -> [NSWindow] { (history.childWindows ?? []).filter(\.isVisible) }
        func scroll() -> ClipboardHistoryImageScrollView? {
            viewers().first?.contentView.flatMap { Fixture.descendants(of: $0).compactMap { $0 as? ClipboardHistoryImageScrollView }.first }
        }
        func shows(_ index: Int) -> Bool { scroll()?.documentView?.frame.size == sizes[index] && table.selectedRow == index }

        history.sendEvent(try key(kVK_Space, " ", in: history))
        Fixture.wait { shows(0) }
        let viewer = try XCTUnwrap(viewers().first)

        history.sendEvent(try key(kVK_RightArrow, "\u{F703}", in: history))
        Fixture.wait { shows(2) }
        let imageScroll = try XCTUnwrap(scroll())
        let initialZoom = imageScroll.magnification
        XCTAssertTrue(history.performKeyEquivalent(with: try key(kVK_ANSI_Equal, "=", [.command], in: history)))
        XCTAssertEqual(imageScroll.magnification, initialZoom * 1.25, accuracy: 0.01)

        viewer.sendEvent(try key(kVK_LeftArrow, "\u{F702}", in: viewer))
        Fixture.wait { shows(0) }
        viewer.sendEvent(try key(kVK_RightArrow, "\u{F703}", in: viewer))
        viewer.sendEvent(try key(kVK_RightArrow, "\u{F703}", in: viewer))
        Fixture.wait { shows(3) }
        viewer.sendEvent(try key(kVK_RightArrow, "\u{F703}", in: viewer))
        let buttons = Fixture.descendants(of: try XCTUnwrap(viewer.contentView)).compactMap { $0 as? ClipboardHistoryButton }
        XCTAssertEqual(buttons.first { $0.accessibleName == "Next Image" }?.isEnabled, false)
        XCTAssertEqual(buttons.first { $0.accessibleName == "Previous Image" }?.isEnabled, true)

        table.selectRowIndexes([1], byExtendingSelection: false)
        table.selectRowIndexes([2], byExtendingSelection: false)
        Fixture.wait { shows(2) }
        XCTAssertEqual(viewers(), [viewer], "every image was shown in the one window")

        viewer.setFrame(NSRect(x: viewer.frame.minX, y: viewer.frame.minY, width: 820, height: 610), display: false)
        let sized = viewer.frame
        XCTAssertEqual(sized.size, NSSize(width: 820, height: 610))
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: viewer)
        viewer.sendEvent(try key(kVK_LeftArrow, "\u{F702}", in: viewer))
        Fixture.wait { shows(0) }
        XCTAssertEqual(viewer.frame, sized)

        history.sendEvent(try key(kVK_Space, " ", in: history))
        Fixture.wait { viewers().isEmpty }
    }

    private func open(_ image: NSImage, size: NSSize) throws -> (ClipboardHistoryTestWindow, ClipboardHistoryImageScrollView) {
        let detail = ClipboardHistoryImageDetailContentView(image: image, source: "Notes") { _ in }
        let fixture = ClipboardHistoryTestWindow(detail, size: size)
        fixture.settle()
        return (fixture, try XCTUnwrap(Fixture.descendants(of: detail).compactMap { $0 as? ClipboardHistoryImageScrollView }.first))
    }

    private func resize(_ fixture: ClipboardHistoryTestWindow, to size: NSSize) {
        fixture.window.setContentSize(size)
        fixture.settle()
    }

    private func bitmap(_ width: Int, _ height: Int) throws -> NSBitmapImageRep {
        try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    }

    private func png(_ width: Int, _ height: Int) throws -> Data {
        try XCTUnwrap(bitmap(width, height).representation(using: .png, properties: [:]))
    }

    private func image(_ width: Int, _ height: Int, pointWidth: CGFloat? = nil) throws -> NSImage {
        let rep = try bitmap(width, height)
        if let pointWidth { rep.size = NSSize(width: pointWidth, height: pointWidth * CGFloat(height) / CGFloat(width)) }
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, clicks: Int = 1, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }

    private func key(_ code: Int, _ characters: String, _ modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: UInt16(code)))
    }
}
