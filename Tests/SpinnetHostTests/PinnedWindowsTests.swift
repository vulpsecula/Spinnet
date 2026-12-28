import AppKit
import SpinnetCore
import SpinnetTestSupport
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

final class PinnedWindowsTests: XCTestCase {
    private static let owner = PluginID("com.example.pin")
    private static let frame = CGRect(x: 100, y: 100, width: 400, height: 300)
    private static let app: pid_t = 501
    private static let otherApp: pid_t = 502

    private final class Picture: PinnedWindowPicture {
        var onStop: (() -> Void)?
        let windowID: CGWindowID
        var shownAt: CGRect?
        var readyAt: CGRect?
        var openings: [CGRect] = []
        var takesClicks = false
        var below: CGWindowID?
        var onRaise: () -> Void = {}
        var click: (() -> Void)?
        var isStopped = false
        init(windowID: CGWindowID) { self.windowID = windowID }
        func show(at frame: CGRect, openings: [CGRect], takesClicks: Bool, onClick: @escaping () -> Void) {
            self.openings = openings
            shownAt = frame; self.takesClicks = takesClicks; click = onClick
        }
        func raise() { below = nil; onRaise() }
        func place(below windowID: CGWindowID) { below = windowID }
        func standBy(at frame: CGRect) { shownAt = nil; readyAt = frame }
        func hide() { shownAt = nil; readyAt = nil }
        func stop() { shownAt = nil; isStopped = true }
    }

    private var windows: [OnScreenWindow] = []
    private var existing: Set<CGWindowID> = []
    private var frontmost: pid_t? = PinnedWindowsTests.app
    private var anotherWindowHasFocus: Bool? = false
    private var focusAnswerDelay: TimeInterval = 0
    /// Counted on the queue that asks, read once it is idle.
    private var focusQuestions = 0
    private var pictures: [CGWindowID: Picture] = [:]
    private var messages: [String] = []
    private var broughtToFront: XCTestExpectation?
    private var now: TimeInterval = 100
    private var raised: [CGWindowID] = []
    private var focusChanged: ((Bool) -> Void)?
    private var input: ((PinnedWindowInput) -> Void)?
    private var coverIsPopUp = false
    private var commandIsDown = false
    private var buttonIsDown = false
    private var frameInApp: CGRect? = PinnedWindowsTests.frame
    private var frameWaits = 0

    private lazy var pinned = PinnedWindows(
        native: .init(windows: { [unowned self] in windows }, exists: { [unowned self] in existing.contains($0) },
                      frontmost: { [unowned self] in frontmost },
                      anotherWindowHasFocus: { [unowned self] _ in
                          Thread.sleep(forTimeInterval: focusAnswerDelay)
                          focusQuestions += 1
                          return anotherWindowHasFocus
                      },
                      bringToFront: { [unowned self] _ in broughtToFront?.fulfill() },
                      frame: { [unowned self] _ in frameInApp },
                      watchFocus: { [unowned self] _, changed in focusChanged = changed; return nil },
                      isPopUp: { [unowned self] _, _ in coverIsPopUp },
                      watchInput: { [unowned self] received in input = received; return nil },
                      isCommandDown: { [unowned self] in commandIsDown },
                      isButtonDown: { [unowned self] in buttonIsDown },
                      waitForNextFrame: { [unowned self] in frameWaits += 1 },
                      now: { [unowned self] in now },
                      makePicture: { [unowned self] target in
                          let picture = Picture(windowID: 1000 + target.windowID)
                          picture.onRaise = { [unowned self] in raised.append(target.windowID) }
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

    func testThePictureIsUpBeforeAnotherAppsWindowCanCoverTheWindow() throws {
        let elsewhere = CGRect(x: 900, y: 100, width: 200, height: 200)
        windows = [window(1, of: Self.app), window(2, of: Self.otherApp, at: elsewhere)]
        let picture = try pin()
        XCTAssertNil(picture.shownAt, "The window itself is in use")

        frontmost = Self.otherApp
        pinned.refresh()
        XCTAssertEqual(picture.shownAt, Self.frame, "Ready before a window is dragged or opened over it")
        XCTAssertFalse(picture.takesClicks, "The uncovered window itself stays usable")

        let moved = Self.frame.offsetBy(dx: 50, dy: 0)
        windows = [window(2, of: Self.otherApp), window(1, of: Self.app, at: moved)]
        pinned.refresh()
        XCTAssertEqual(picture.shownAt, moved)
        XCTAssertTrue(picture.takesClicks)

        frontmost = Self.app
        pinned.refresh()
        XCTAssertNotNil(picture.shownAt, "Its App is in front, but the window is not up yet")
        windows.reverse()
        pinned.refresh()
        XCTAssertNil(picture.shownAt)

        frontmost = Self.otherApp
        windows = [window(3, of: Self.otherApp, layer: 25), window(1, of: Self.app)]
        pinned.refresh()
        XCTAssertFalse(picture.takesClicks, "Menus above ordinary windows do not cover it")
    }

    func testTheSharingIndicatorOfACapturedWindowDoesNotCoverIt() throws {
        frontmost = Self.otherApp
        let indicator = window(3, of: Self.app, at: CGRect(x: 106, y: 106, width: 66, height: 20))
        windows = [indicator, window(1, of: Self.app)]
        let picture = try pin()
        XCTAssertFalse(picture.takesClicks, "The uncovered window itself stays usable")

        windows.insert(window(4, of: Self.app, at: Self.frame.offsetBy(dx: 50, dy: 0)), at: 0)
        pinned.refresh()
        XCTAssertTrue(picture.takesClicks)
    }

    func testAClickOnAWindowBehindShowsThePictureAtOnce() throws {
        let behind = Self.frame.offsetBy(dx: 200, dy: 0)
        windows = [window(1, of: Self.app), window(2, of: Self.app, at: behind)]
        let picture = try pin()
        input?(.button(CGPoint(x: 150, y: 150), isDown: true))
        XCTAssertNil(picture.shownAt, "A click on the window itself changes nothing")
        XCTAssertEqual(picture.readyAt, Self.frame)
        XCTAssertEqual(frameWaits, 0)

        input?(.button(CGPoint(x: 650, y: 150), isDown: true))
        XCTAssertEqual(frameWaits, 1, "The click waits until the picture is on screen")
        input?(.button(CGPoint(x: 650, y: 150), isDown: true))
        XCTAssertEqual(frameWaits, 1)
        XCTAssertEqual(picture.shownAt, Self.frame)

        now += 1.6
        pinned.refresh()
        XCTAssertNil(picture.shownAt, "The click raised nothing")
    }

    func testShortcutsAndClicksOutsideTheWindowShowThePictureFirst() throws {
        windows = [window(8, of: 1, layer: 24, at: CGRect(x: 0, y: 0, width: 1440, height: 30)),
                   window(7, of: 1, layer: 1000, at: CGRect(x: 0, y: 0, width: 1440, height: 900)), window(1, of: Self.app)]
        let picture = try pin()
        for (shown, held) in [(PinnedWindowInput.command, 0.4), (.button(CGPoint(x: 20, y: 10), isDown: true), 1.4), (.button(CGPoint(x: 1000, y: 800), isDown: true), 1.4)] {
            input?(shown)
            XCTAssertEqual(picture.shownAt, Self.frame, "\(shown)")
            now += held
            pinned.refresh()
            XCTAssertNotNil(picture.shownAt, "\(shown) may still open a window")
            now += 0.2
            pinned.refresh()
            XCTAssertNil(picture.shownAt, "\(shown) brought no window up")
        }
        input?(.button(CGPoint(x: 150, y: 150), isDown: true))
        XCTAssertNil(picture.shownAt, "A clear overlay of another App is not what was clicked")
        XCTAssertEqual(frameWaits, 3)
    }

    func testThePictureWaitsForCommandToComeUp() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        commandIsDown = true
        input?(.command)
        for _ in 0..<5 { now += 0.4; pinned.refresh() }
        XCTAssertNotNil(picture.shownAt, "Cmd-Tab has not switched yet")
        commandIsDown = false
        now += 0.4
        pinned.refresh()
        now += 0.4
        pinned.refresh()
        XCTAssertNotNil(picture.shownAt)
        now += 0.2
        pinned.refresh()
        XCTAssertNil(picture.shownAt)
    }

    func testAPopUpOfTheWindowIsNotLeftUnderThePicture() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        input?(.command)
        XCTAssertNotNil(picture.shownAt)

        windows.insert(window(4, of: Self.app, at: Self.frame.insetBy(dx: 50, dy: 50)), at: 0)
        coverIsPopUp = true
        pinned.refresh()
        settle()
        XCTAssertNil(picture.shownAt)
        input?(.command)
        XCTAssertNil(picture.shownAt, "Shortcuts work in the pop-up")
        input?(.button(CGPoint(x: 200, y: 200), isDown: true))
        XCTAssertNil(picture.shownAt)
    }

    func testThePictureStaysWhileTheAppIsTooBusyToAnswer() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        anotherWindowHasFocus = nil
        input?(.command)
        for _ in 0..<3 { settle(); now += 0.4; pinned.refresh() }
        XCTAssertNotNil(picture.shownAt)

        anotherWindowHasFocus = false
        settle()
        now += 0.6
        pinned.refresh()
        settle()
        XCTAssertNil(picture.shownAt)
    }

    func testATitledWindowIsNeverTakenForAPopUp() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        input?(.command)
        coverIsPopUp = true
        windows.insert(OnScreenWindow(id: 4, processIdentifier: Self.app, layer: 0, frame: Self.frame, hasTitle: true), at: 0)
        pinned.refresh()
        settle()
        XCTAssertNotNil(picture.shownAt, "Accessibility does not list the new window yet")
    }

    func testAWindowThatMovesIsNotFollowedByItsPicture() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        input?(.command)
        windows = [window(1, of: Self.app, at: Self.frame.offsetBy(dx: 30, dy: 0))]
        pinned.refresh()
        XCTAssertNil(picture.shownAt)
    }

    func testThePictureIsAwayWhileItsWindowIsDragged() throws {
        frontmost = Self.otherApp
        windows = [window(1, of: Self.app), window(2, of: Self.otherApp, at: Self.frame.offsetBy(dx: 50, dy: 200))]
        let picture = try pin()
        XCTAssertNotNil(picture.shownAt)

        buttonIsDown = true
        input?(.button(CGPoint(x: 150, y: 110), isDown: true))
        XCTAssertNil(picture.shownAt, "Away before the window can move")
        var frame = Self.frame
        for _ in 0..<5 {
            now += 0.1
            frame.origin.x += 30
            windows[0] = window(1, of: Self.app, at: frame)
            pinned.refresh()
            XCTAssertNil(picture.shownAt)
            XCTAssertEqual(picture.readyAt, frame)
        }

        buttonIsDown = false
        input?(.button(CGPoint(x: 600, y: 710), isDown: false))
        XCTAssertNil(picture.shownAt, "Letting go brings nothing over the window")
        pinned.refresh()
        XCTAssertEqual(picture.shownAt, frame)
    }

    func testAWindowCoveredWhileAButtonIsHeldOnItShowsItsPicture() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        buttonIsDown = true
        input?(.button(CGPoint(x: 150, y: 150), isDown: true))
        windows.insert(window(2, of: Self.otherApp), at: 0)
        now += 1
        pinned.refresh()
        XCTAssertNotNil(picture.shownAt, "A file dragged out of it brings another App forward")
    }

    func testAMissedReleaseDoesNotKeepThePictureAway() throws {
        frontmost = Self.otherApp
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        input?(.button(CGPoint(x: 150, y: 150), isDown: true))
        XCTAssertNil(picture.shownAt)
        now += 0.3
        pinned.refresh()
        XCTAssertNotNil(picture.shownAt)
    }

    func testStageManagersOwnWindowOverADraggedOneIsLeftOut() {
        func entry(_ id: Int, _ owner: String) -> [String: Any] {
            [kCGWindowNumber as String: NSNumber(value: id), kCGWindowOwnerPID as String: NSNumber(value: 7), kCGWindowLayer as String: NSNumber(value: 0),
             kCGWindowOwnerName as String: owner, kCGWindowBounds as String: Self.frame.dictionaryRepresentation]
        }
        XCTAssertEqual(OnScreenWindow.list([entry(1, "WindowManager"), entry(2, "TextEdit")]).map(\.id), [2])
    }

    func testAPictureFollowsAMovingWindowClosely() throws {
        frontmost = Self.otherApp
        windows = [window(2, of: Self.otherApp), window(1, of: Self.app)]
        let picture = try pin()
        windows[1] = window(1, of: Self.app, at: Self.frame.offsetBy(dx: 10, dy: 0))
        pinned.refresh()
        let moved = Self.frame.offsetBy(dx: 20, dy: 0)
        windows[1] = window(1, of: Self.app, at: moved)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertEqual(picture.shownAt, moved, "Sooner than the usual ten times a second")
    }

    func testTheWindowsAreCheckedLessOftenWhileNothingHappens() throws {
        windows = [window(2, of: Self.otherApp, at: Self.frame.offsetBy(dx: 900, dy: 0)), window(1, of: Self.app)]
        frontmost = Self.otherApp
        _ = try pin()
        func rest() { now += 3.1; pinned.refresh() }
        XCTAssertEqual(pinned.currentRefreshInterval, 0.1)
        rest()
        XCTAssertEqual(pinned.currentRefreshInterval, 0.5)
        input?(.button(CGPoint(x: 1, y: 1), isDown: true))
        XCTAssertEqual(pinned.currentRefreshInterval, 0.1, "input")
        rest()
        windows[1] = window(1, of: Self.app, at: Self.frame.offsetBy(dx: 5, dy: 0))
        pinned.refresh()
        XCTAssertEqual(pinned.currentRefreshInterval, 0.1, "a window moved")
        frontmost = Self.app
        windows.reverse()
        rest(); rest()
        XCTAssertEqual(pinned.currentRefreshInterval, 0.1, "the window in use has no picture up yet")
    }

    func testANotificationEndsTheRest() throws {
        windows = [window(1, of: Self.app)]
        frontmost = Self.otherApp
        _ = try pin()
        let isWatching = expectation(for: NSPredicate { [unowned self] _, _ in focusChanged != nil }, evaluatedWith: nil)
        wait(for: [isWatching], timeout: 5)
        now += 3.1
        pinned.refresh()
        XCTAssertEqual(pinned.currentRefreshInterval, 0.5)
        focusChanged?(false)
        XCTAssertEqual(pinned.currentRefreshInterval, 0.1)
    }

    func testAThumbnailInStageManagersStripHasNoPictureOverIt() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        frontmost = Self.otherApp
        windows = [window(2, of: Self.otherApp), window(1, of: Self.app, at: CGRect(x: 48, y: 438, width: 76, height: 77))]
        pinned.refresh()
        XCTAssertNil(picture.shownAt, "The App may be slow to tell")
        settle()
        pinned.refresh()
        XCTAssertNil(picture.shownAt, "It would hide the App's icon")

        windows = [window(2, of: Self.otherApp), window(1, of: Self.app)]
        pinned.refresh()
        XCTAssertEqual(picture.shownAt, Self.frame, "Back at its real size")
    }

    func testAWindowItsAppMakesSmallerKeepsItsPicture() throws {
        frontmost = Self.otherApp
        let smaller = Self.frame.insetBy(dx: 50, dy: 50)
        windows = [window(2, of: Self.otherApp), window(1, of: Self.app)]
        let picture = try pin()
        frameInApp = smaller
        windows[1] = window(1, of: Self.app, at: smaller)
        pinned.refresh()
        settle()
        pinned.refresh()
        XCTAssertEqual(picture.shownAt, smaller)
    }

    func testAWindowLeftAloneShowsNoPicture() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        now += 60
        pinned.refresh()
        XCTAssertNil(picture.shownAt, "Drawing it all the time costs power")
    }

    func testPicturesOverTheWindowInUseShowItsIndicator() throws {
        let indicator = CGRect(x: 106, y: 106, width: 66, height: 20)
        windows = [window(3, of: Self.app, at: indicator), window(1, of: Self.app),
                   window(2, of: Self.otherApp, at: Self.frame.offsetBy(dx: -50, dy: -50))]
        let first = try pin(1), second = try pin(2)
        XCTAssertEqual(second.below, 1)
        input?(.command)
        XCTAssertNil(second.below, "A new window would cover it")
        XCTAssertEqual(second.openings, [indicator])
        XCTAssertEqual(first.openings, [indicator])
    }

    func testOnlyShortcutsAndReturnCountAsCommands() {
        func input(_ type: CGEventType, _ key: Int64 = 0, _ flags: CGEventFlags = []) -> PinnedWindowInput? {
            PinnedWindowInput(type: type, keyCode: key, flags: flags, location: CGPoint(x: 3, y: 4))
        }
        XCTAssertNil(input(.keyDown, 45))
        XCTAssertNil(input(.keyDown, 45, .maskShift))
        XCTAssertEqual(input(.keyDown, 45, .maskCommand), .command)
        XCTAssertEqual(input(.keyDown, 36), .command)
        XCTAssertNil(input(.scrollWheel))
        XCTAssertNil(input(.leftMouseDragged))
        XCTAssertEqual(input(.otherMouseUp), .button(CGPoint(x: 3, y: 4), isDown: false))
        XCTAssertEqual(input(.leftMouseDown), .button(CGPoint(x: 3, y: 4), isDown: true))
    }

    func testPinnedWindowsKeepTheirOrderAndNeverCoverTheOneInUse() throws {
        frontmost = 503
        windows = [window(1, of: Self.app), window(2, of: Self.otherApp)]
        let first = try pin(1), second = try pin(2)
        raised = []
        windows = [window(9, of: 503), window(2, of: Self.otherApp), window(1, of: Self.app)]
        pinned.refresh()
        XCTAssertEqual(raised, [1, 2], "The window used last ends up in front")
        pinned.refresh()
        XCTAssertEqual(raised, [1, 2], "An unchanged order is left alone")

        frontmost = Self.app
        windows = [window(1, of: Self.app), window(9, of: 503), window(2, of: Self.otherApp)]
        pinned.refresh()
        XCTAssertNil(first.shownAt)
        XCTAssertNotNil(second.shownAt)
        XCTAssertEqual(second.below, 1)

        frontmost = 503
        windows = [window(9, of: 503), window(1, of: Self.app), window(1002, of: 1), window(2, of: Self.otherApp)]
        raised = []
        pinned.refresh()
        XCTAssertEqual(raised, [2, 1])
        XCTAssertNil(second.below)
    }

    func testInItsOwnAppThePictureShowsForAnotherWindowButNotForASheet() throws {
        windows = [window(2, of: Self.app), window(1, of: Self.app)]
        let picture = try pin()
        settle()
        XCTAssertNil(picture.shownAt, "A sheet or pop-up of the window must stay usable")

        anotherWindowHasFocus = true
        focusChanged?(false)
        settle()
        XCTAssertEqual(picture.shownAt, Self.frame)
    }

    func testInItsOwnAppThePictureIsUpBeforeAnotherWindowCanCoverTheWindow() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        settle()
        XCTAssertNil(picture.shownAt)

        anotherWindowHasFocus = true
        focusChanged?(false)
        settle()
        XCTAssertEqual(picture.shownAt, Self.frame, "The new window is in use before it is on screen")
        XCTAssertFalse(picture.takesClicks)

        anotherWindowHasFocus = false
        focusChanged?(false)
        settle()
        XCTAssertNil(picture.shownAt)
    }

    func testAWindowItsOwnAppHasJustMadeIsExpectedToCoverIt() throws {
        windows = [window(1, of: Self.app)]
        let picture = try pin()
        settle()
        XCTAssertNil(picture.shownAt)

        focusChanged?(true)
        XCTAssertEqual(picture.shownAt, Self.frame, "Up before the new window has the focus")
        XCTAssertFalse(picture.takesClicks)

        now += 1
        pinned.refresh()
        XCTAssertNil(picture.shownAt, "The new window went elsewhere")
    }

    func testAHiddenWindowStaysPinnedAndAClosedOneDoesNot() throws {
        frontmost = Self.otherApp
        windows = [window(2, of: Self.otherApp), window(1, of: Self.app)]
        let picture = try pin()
        XCTAssertNotNil(picture.shownAt)

        windows = [window(1001, of: 9, layer: 3)]
        pinned.refresh()
        XCTAssertNil(picture.shownAt)
        XCTAssertFalse(picture.isStopped)

        existing = []
        pinned.refresh()
        XCTAssertTrue(picture.isStopped)
        XCTAssertEqual(messages, ["Window pinned"], "Closing the window says nothing")
    }

    func testThePictureStaysOnTheDesktopOfItsWindow() throws {
        frontmost = Self.otherApp
        windows = [window(2, of: Self.otherApp), window(1, of: Self.app)]
        let picture = try pin()
        windows = []
        pinned.refresh()
        XCTAssertNotNil(picture.shownAt, "It must not go up again on the Desktop being left")
    }

    func testAPictureLeftOnAnotherDesktopIsPutUpAgain() throws {
        frontmost = Self.otherApp
        let desktop = [window(2, of: Self.otherApp), window(1, of: Self.app)]
        windows = [window(1001, of: 9, layer: 3)] + desktop
        let picture = try pin()
        raised = []
        windows = desktop
        pinned.refresh()
        XCTAssertEqual(raised, [], "macOS may not list it yet")
        now += 0.4
        pinned.refresh()
        XCTAssertEqual(raised, [1])
        XCTAssertEqual(picture.shownAt, Self.frame)

        windows = [window(1001, of: 9, layer: 3)] + desktop
        now += 0.4
        pinned.refresh()
        now += 0.4
        pinned.refresh()
        XCTAssertEqual(raised, [1])
    }

    func testWindowsOfOneAppDoNotKeepAskingForEachOther() throws {
        windows = [window(1, of: Self.app), window(2, of: Self.app)]
        focusAnswerDelay = 0.002
        _ = (try pin(1), try pin(2))
        settle()
        focusQuestions = 0
        pinned.refresh()
        pinned.refresh()
        settle()
        XCTAssertLessThan(focusQuestions, 20, "The answer for one asked again for the other, without end")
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

    func testTheLimitMatchesThePublishedPage() {
        XCTAssertPublished("no more than 8 windows can be pinned at once", in: "reference/host-services.md")
        XCTAssertEqual(PinnedWindows.limit, 8)
    }

    func testTheFocusedWindowIsTheFrontmostOfItsAppWithItsFrame() {
        let list = [window(5, of: Self.otherApp), window(6, of: Self.app, at: Self.frame.insetBy(dx: 40, dy: 40)),
                    window(7, of: Self.app), window(8, of: Self.app)]
        XCTAssertEqual(OnScreenWindow.frontmost(of: Self.app, at: Self.frame, among: list)?.id, 7)
        XCTAssertNil(OnScreenWindow.frontmost(of: 503, at: Self.frame, among: list))
    }

    func testAWindowOffScreenStillExists() {
        _ = NSApplication.shared
        let panel = HostPanel(contentRect: NSRect(x: 0, y: 0, width: 20, height: 20), styleMask: .borderless,
                              backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        let id = CGWindowID(panel.windowNumber)
        XCTAssertFalse(OnScreenWindow.current().contains { $0.id == id })
        XCTAssertTrue(OnScreenWindow.exists(id), "A minimised or hidden window stays pinned")
        XCTAssertFalse(OnScreenWindow.exists(CGWindowID(Int32.max)))
    }

    /// Answers cross the pins' own queue and come back to main.
    private func settle() {
        let settled = expectation(description: "answers delivered")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { settled.fulfill() }
        wait(for: [settled], timeout: 2)
    }
}
