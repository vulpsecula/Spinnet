import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class PinnedWindowsTests: XCTestCase {
    private static let owner = PluginID("com.example.pin")
    private static let frame = CGRect(x: 100, y: 100, width: 400, height: 300)
    private static let app: pid_t = 501
    private static let otherApp: pid_t = 502

    private final class Picture: PinnedWindowPicture {
        var onStop: (() -> Void)?
        var shownAt: CGRect?
        var click: (() -> Void)?
        var isStopped = false
        func show(at frame: CGRect, onClick: @escaping () -> Void) { shownAt = frame; click = onClick }
        func hide() { shownAt = nil }
        func stop() { shownAt = nil; isStopped = true }
    }

    private var windows: [OnScreenWindow] = []
    private var existing: Set<CGWindowID> = []
    private var frontmost: pid_t? = PinnedWindowsTests.app
    private var anotherWindowHasFocus = false
    private var pictures: [CGWindowID: Picture] = [:]
    private var messages: [String] = []
    private var broughtToFront: XCTestExpectation?

    private lazy var pinned = PinnedWindows(
        native: .init(windows: { [unowned self] in windows }, exists: { [unowned self] in existing.contains($0) },
                      frontmost: { [unowned self] in frontmost },
                      anotherWindowHasFocus: { [unowned self] _ in anotherWindowHasFocus },
                      bringToFront: { [unowned self] _ in broughtToFront?.fulfill() },
                      makePicture: { [unowned self] target in
                          let picture = Picture()
                          pictures[target.windowID] = picture
                          return picture
                      }),
        report: { [unowned self] in messages.append($0) }
    )

    override func tearDown() {
        pinned.unpinAll()
        super.tearDown()
    }

    private func window(_ id: CGWindowID, of app: pid_t, layer: Int = 0, at frame: CGRect = PinnedWindowsTests.frame) -> OnScreenWindow {
        OnScreenWindow(id: id, processIdentifier: app, layer: layer, frame: frame)
    }

    private func target(_ id: CGWindowID, of app: pid_t = PinnedWindowsTests.app) -> PinnedWindowTarget {
        PinnedWindowTarget(windowID: id, processIdentifier: app, element: AXUIElementCreateApplication(app), frame: Self.frame)
    }

    private func pin(_ id: CGWindowID = 1) throws -> Picture {
        existing.insert(id)
        try pinned.toggle(target(id), owner: Self.owner)
        return try XCTUnwrap(pictures[id])
    }

    func testThePictureShowsOnlyWhileAnotherAppCouldCoverTheWindow() throws {
        windows = [window(1, of: Self.app), window(2, of: Self.otherApp)]
        let picture = try pin()
        XCTAssertNil(picture.shownAt, "The window itself is in front")

        frontmost = Self.otherApp
        pinned.refresh()
        XCTAssertEqual(picture.shownAt, Self.frame, "Ready before the other window comes forward")

        let moved = Self.frame.offsetBy(dx: 50, dy: 0)
        windows = [window(2, of: Self.otherApp), window(1, of: Self.app, at: moved)]
        pinned.refresh()
        XCTAssertEqual(picture.shownAt, moved)

        windows = [window(2, of: Self.otherApp, at: CGRect(x: 900, y: 100, width: 200, height: 200)), window(1, of: Self.app)]
        pinned.refresh()
        XCTAssertNil(picture.shownAt, "Side by side, the window itself stays usable")

        windows = [window(3, of: Self.otherApp, layer: 25), window(1, of: Self.app)]
        pinned.refresh()
        XCTAssertNil(picture.shownAt, "Menus and panels above ordinary windows cover it as they do any window")
    }

    func testInItsOwnAppThePictureShowsForAnotherWindowButNotForASheet() throws {
        windows = [window(2, of: Self.app), window(1, of: Self.app)]
        let picture = try pin()
        settle()
        XCTAssertNil(picture.shownAt, "A sheet or pop-up of the window must stay usable")

        anotherWindowHasFocus = true
        pinned.refresh()
        settle()
        XCTAssertEqual(picture.shownAt, Self.frame)
    }

    func testAHiddenWindowStaysPinnedAndAClosedOneDoesNot() throws {
        frontmost = Self.otherApp
        windows = [window(2, of: Self.otherApp), window(1, of: Self.app)]
        let picture = try pin()
        XCTAssertNotNil(picture.shownAt)

        windows = []
        pinned.refresh()
        XCTAssertNil(picture.shownAt)
        XCTAssertFalse(picture.isStopped)

        existing = []
        pinned.refresh()
        XCTAssertTrue(picture.isStopped)
        XCTAssertEqual(messages, ["Window pinned"], "Closing the window says nothing")
    }

    func testTogglingAgainUnpinsOnlyThatWindow() throws {
        let first = try pin(1), second = try pin(2)
        try pinned.toggle(target(1), owner: Self.owner)
        XCTAssertTrue(first.isStopped)
        XCTAssertFalse(second.isStopped)
        XCTAssertEqual(messages, ["Window pinned", "Window pinned", "Window unpinned"])
    }

    func testAPluginThatGoesAwayTakesItsPins() throws {
        let own = try pin(1)
        existing.insert(2)
        try pinned.toggle(target(2), owner: PluginID("com.example.other"))
        pinned.unpinAll(of: Self.owner)
        XCTAssertTrue(own.isStopped)
        XCTAssertEqual(pictures[2]?.isStopped, false)
    }

    func testACaptureTheUserStopsUnpinsTheWindow() throws {
        let picture = try pin()
        picture.onStop?()
        settle()
        XCTAssertTrue(picture.isStopped)
        XCTAssertEqual(messages.last, "Window unpinned")
    }

    func testClickingThePictureBringsTheWindowForward() throws {
        frontmost = Self.otherApp
        windows = [window(2, of: Self.otherApp), window(1, of: Self.app)]
        let picture = try pin()
        broughtToFront = expectation(description: "window brought to front")
        picture.click?()
        waitForExpectations(timeout: 2)
    }

    func testSpinnetsOwnWindowsAndTooManyPinsAreRefused() throws {
        XCTAssertThrowsError(try pinned.toggle(target(99, of: ProcessInfo.processInfo.processIdentifier), owner: Self.owner)) {
            XCTAssertEqual(HostFailureWording.hostReason("\($0)"), "Spinnet's own windows cannot be pinned.")
        }
        for id in 1...CGWindowID(PinnedWindows.limit) { _ = try pin(id) }
        XCTAssertThrowsError(try pin(50)) {
            XCTAssertEqual(HostFailureWording.hostReason("\($0)"), "Unpin another window first.")
        }
    }

    func testTheFocusedWindowIsTheFrontmostOfItsAppWithItsFrame() {
        let list = [window(5, of: Self.otherApp), window(6, of: Self.app, at: Self.frame.insetBy(dx: 40, dy: 40)),
                    window(7, of: Self.app), window(8, of: Self.app)]
        XCTAssertEqual(OnScreenWindow.frontmost(of: Self.app, at: Self.frame, among: list)?.id, 7)
        XCTAssertNil(OnScreenWindow.frontmost(of: 503, at: Self.frame, among: list))
    }

    /// Answers cross the pins' own queue and come back to main.
    private func settle() {
        let settled = expectation(description: "answers delivered")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { settled.fulfill() }
        wait(for: [settled], timeout: 2)
    }
}
