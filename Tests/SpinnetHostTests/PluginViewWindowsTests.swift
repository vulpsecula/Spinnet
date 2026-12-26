import SpinnetTestSupport
import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class PluginViewWindowsTests: XCTestCase {
    private var harness: PluginViewHarness!

    override func setUpWithError() throws {
        harness = try PluginViewHarness()
    }

    func testAViewAppearsNearThePointerAndTakesFocus() throws {
        harness.pointer = NSPoint(x: 300, y: 500)
        try harness.present(PluginViewHarness.form(title: "First"))

        let window = try XCTUnwrap(harness.window())
        XCTAssertEqual(window.shownNear, [NSPoint(x: 300, y: 500)])
        XCTAssertEqual(harness.windows.model(for: harness.pluginID)?.description.title, "First")
        XCTAssertEqual(harness.windows.model(for: harness.pluginID)?.origin, harness.frontmost,
                       "The view remembers the App it came from")
    }

    func testPresentingAgainReplacesTheViewInPlaceAndKeepsItsPin() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        model.isPinned = true
        harness.frontmost = PluginViewOrigin(processIdentifier: 7, name: "Notes")

        try harness.present(PluginViewHarness.form(title: "Second"))

        XCTAssertTrue(harness.window() === window)
        XCTAssertTrue(harness.windows.model(for: harness.pluginID) === model)
        XCTAssertEqual(model.description.title, "Second")
        XCTAssertTrue(model.isPinned)
        XCTAssertEqual(window.shownNear.count, 1, "The window is not moved or shown again")
        XCTAssertEqual(window.focuses, 1, "The replaced view takes the keyboard again where it is")
        XCTAssertEqual(window.title, "Second", "VoiceOver reads the replacing view's title")
        XCTAssertEqual(model.origin, harness.frontmost, "Presenting again comes from the App now in front")
        XCTAssertEqual(window.closes, 0)
    }

    func testACallBringsTheViewForwardWhereItIs() throws {
        harness = try PluginViewHarness(declaresHostOperations: true)
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())

        XCTAssertTrue(harness.sessions.call(try harness.action()))
        XCTAssertEqual(window.focuses, 1, "Forward before the call runs")
        XCTAssertEqual(harness.events.last?.event, .called)
        harness.finishEvent(with: .object(["view": PluginViewHarness.form(title: "Second"), "state": .null]))

        XCTAssertTrue(harness.window() === window)
        XCTAssertEqual(harness.windows.model(for: harness.pluginID)?.description.title, "Second")
        XCTAssertEqual(window.focuses, 1, "Its answer does not take the keyboard again")
        XCTAssertEqual(window.shownNear.count, 1)
        XCTAssertEqual(window.closes, 0)

        harness = try PluginViewHarness()
        try harness.present(PluginViewHarness.form(title: "First"))
        XCTAssertFalse(harness.sessions.call(try harness.action()))
        XCTAssertEqual(harness.window()?.focuses, 0)
    }

    func testViewsOfDifferentPluginsCoexist() throws {
        try harness.present(PluginViewHarness.form(title: "Mine"))
        let other = PluginID("com.example.other")
        try harness.present(PluginViewHarness.form(title: "Theirs"), pluginID: other)

        XCTAssertNotNil(harness.window())
        XCTAssertNotNil(harness.window(for: other))
        XCTAssertFalse(harness.window() === harness.window(for: other))
        XCTAssertEqual(harness.window()?.closes, 0)
    }

    func testAnUnpinnedViewClosesWhenItLosesFocus() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())
        let session = try XCTUnwrap(harness.sessions.session(for: harness.pluginID))

        window.onResignKey?()

        XCTAssertTrue(session.isEnded)
        XCTAssertEqual(window.closes, 1)
        XCTAssertNil(harness.windows.model(for: harness.pluginID))
        XCTAssertNil(harness.sessions.session(for: harness.pluginID))
    }

    func testAPinnedViewStaysWhenItLosesFocus() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())
        harness.windows.model(for: harness.pluginID)?.isPinned = true

        window.onResignKey?()

        XCTAssertEqual(window.closes, 0)
        XCTAssertNotNil(harness.sessions.session(for: harness.pluginID))
    }

    func testAViewFloatsOnlyWhilePinned() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())
        XCTAssertFalse(window.floats)

        harness.windows.model(for: harness.pluginID)?.isPinned = true
        XCTAssertTrue(window.floats)

        harness.windows.model(for: harness.pluginID)?.isPinned = false
        XCTAssertFalse(window.floats)
    }

    func testClosingTheWindowEndsTheSession() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())
        let session = try XCTUnwrap(harness.sessions.session(for: harness.pluginID))

        window.onUserClose?()

        XCTAssertTrue(session.isEnded)
        XCTAssertEqual(window.closes, 1)
        XCTAssertEqual(harness.provider.ended.count, 1, "Its Host-Fetched Sections are cancelled")
    }

    func testASessionEndedElsewhereClosesItsWindow() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())

        harness.sessions.end(pluginID: harness.pluginID, because: .pluginChanged)

        XCTAssertEqual(window.closes, 1)
        try harness.present(PluginViewHarness.form(title: "Again"))
        XCTAssertFalse(harness.window() === window)
    }

    func testLosingAccessClosesTheWindowWithoutAReport() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())

        harness.sessions.end(pluginID: harness.pluginID, because: .capabilityRevoked)

        XCTAssertEqual(window.closes, 1)
        XCTAssertEqual(harness.reports, [])
    }

    func testAProtocolViolationClosesTheViewAndIsReported() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())
        harness.sessions.session(for: harness.pluginID)?.send(.submitted(values: .null))
        harness.finishEvent(with: .object(["view": .object(["title": .string("No component")])]))

        XCTAssertEqual(window.closes, 1)
        XCTAssertEqual(harness.reports.count, 1)
        XCTAssertTrue(harness.reports[0].contains("View Gallery"), harness.reports[0])
    }

    func testTheSectionProviderHearsOfEachViewItsSectionsBelongTo() throws {
        let fetched = PluginViewHarness.detail(sections: [
            .object(["id": .string("local"), "text": .string("Here")]),
            .object(["id": .string("remote"), "title": .string("Remote"), "fetch": .object(["mode": .string("show")])])
        ])
        try harness.present(fetched)
        XCTAssertEqual(harness.provider.presented.map { $0.map(\.id) }, [["remote"]])

        let session = try XCTUnwrap(harness.sessions.session(for: harness.pluginID))
        session.send(.actionChosen("refresh"))
        XCTAssertEqual(harness.provider.presented.count, 1, "Busy alone changes no sections")
        harness.finishEvent(with: .object(["view": PluginViewHarness.detail(sections: [
            .object(["id": .string("other"), "fetch": .object([:])])
        ])]))
        XCTAssertEqual(harness.provider.presented.map { $0.map(\.id) }, [["remote"], ["other"]])

        session.send(.actionChosen("refresh"))
        harness.finishEvent(with: .object(["view": PluginViewHarness.detail(sections: [
            .object(["id": .string("other"), "fetch": .object([:])])
        ])]))
        XCTAssertEqual(harness.provider.presented.count, 3, "The same view answered again asks again")

        try harness.present(PluginViewHarness.detail(sections: [
            .object(["id": .string("other"), "fetch": .object([:])])
        ]))
        XCTAssertEqual(harness.provider.presented.count, 4, "Presenting again asks again")
    }

    func testThePinAndThePinnedGeometryComeBackOnTheNextOpening() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let first = try XCTUnwrap(harness.window())
        harness.windows.model(for: harness.pluginID)?.isPinned = true
        let placed = PluginPanelGeometry(frame: NSRect(x: 900, y: 100, width: 600, height: 500), isUserSized: true)
        first.userChangedGeometry(to: placed)
        first.onUserClose?()

        try harness.present(PluginViewHarness.form(title: "Again"))

        let again = try XCTUnwrap(harness.window())
        XCTAssertFalse(again === first)
        XCTAssertEqual(harness.windows.model(for: harness.pluginID)?.isPinned, true)
        XCTAssertTrue(again.floats)
        XCTAssertEqual(again.restored, [placed])
    }

    func testAPageThatCannotBeResizedKeepsTheRememberedPinnedSize() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())
        harness.windows.model(for: harness.pluginID)?.isPinned = true
        let sized = PluginPanelGeometry(frame: NSRect(x: 900, y: 100, width: 600, height: 500), isUserSized: true)
        window.userChangedGeometry(to: sized)
        let moved = NSRect(x: 300, y: 250, width: 440, height: 180)
        window.userChangedGeometry(to: PluginPanelGeometry(frame: moved, isUserSized: false))
        window.onUserClose?()

        try harness.present(PluginViewHarness.form(title: "Again"))

        let again = try XCTUnwrap(harness.window())
        XCTAssertEqual(again.restored, [PluginPanelGeometry(frame: NSRect(x: 300, y: 430 - 500, width: 600, height: 500),
                                                            isUserSized: true)],
                       "The top-left it moved to, with the user's size")
    }

    func testAfterUnpinningTheNextOpeningIsBesideThePointer() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let first = try XCTUnwrap(harness.window())
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        model.isPinned = true
        let placed = PluginPanelGeometry(frame: NSRect(x: 900, y: 100, width: 600, height: 500), isUserSized: true)
        first.userChangedGeometry(to: placed)
        model.isPinned = false
        XCTAssertEqual(first.closes, 0)
        XCTAssertEqual(first.restored, [nil], "Unpinning does not reshape the open window")
        first.onUserClose?()

        harness.pointer = NSPoint(x: 200, y: 300)
        try harness.present(PluginViewHarness.form(title: "Again"))

        let again = try XCTUnwrap(harness.window())
        XCTAssertEqual(harness.windows.model(for: harness.pluginID)?.isPinned, false)
        XCTAssertEqual(again.shownNear, [NSPoint(x: 200, y: 300)])
        XCTAssertEqual(again.restored, [nil])
        XCTAssertEqual(harness.pins.geometry(for: harness.pluginID), placed)
    }

    func testAnUnpinnedWindowsGeometryIsNotRemembered() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())
        window.userChangedGeometry(to: PluginPanelGeometry(frame: NSRect(x: 1, y: 2, width: 500, height: 300),
                                                           isUserSized: true))
        XCTAssertNil(harness.pins.geometry(for: harness.pluginID))

        window.geometry = PluginPanelGeometry(frame: NSRect(x: 5, y: 6, width: 440, height: 200), isUserSized: false)
        harness.windows.model(for: harness.pluginID)?.isPinned = true
        XCTAssertEqual(harness.pins.geometry(for: harness.pluginID), window.geometry)
    }

    func testARestartOpensNoViewAndTheNextOpeningRestoresThePin() throws {
        let suite = "PluginViewWindowsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        harness = try PluginViewHarness(pins: PluginViewPins(defaults: defaults))
        try harness.present(PluginViewHarness.form(title: "First"))
        harness.windows.model(for: harness.pluginID)?.isPinned = true
        let placed = PluginPanelGeometry(frame: NSRect(x: 900, y: 100, width: 600, height: 500), isUserSized: true)
        try XCTUnwrap(harness.window()).userChangedGeometry(to: placed)

        harness = try PluginViewHarness(pins: PluginViewPins(defaults: defaults))
        XCTAssertNil(harness.window(), "Nothing opens until the Plugin is called")

        try harness.present(PluginViewHarness.form(title: "Again"))
        XCTAssertEqual(harness.windows.model(for: harness.pluginID)?.isPinned, true)
        XCTAssertEqual(harness.window()?.restored, [placed])
    }

    func testAToastWithAViewShowsInsideIt() throws {
        try harness.present(PluginViewHarness.form(title: "First"), toast: "Ready")
        XCTAssertEqual(harness.windows.model(for: harness.pluginID)?.toast, "Ready")
        XCTAssertEqual(harness.feedback, [])
    }

    func testAToastForACoveredViewShowsAsTheHostsOwnToast() throws {
        try harness.present(PluginViewHarness.form(title: "First"))
        let window = try XCTUnwrap(harness.window())
        window.isFrontmost = false
        try harness.present(PluginViewHarness.form(title: "First"), toast: "Moved")
        XCTAssertNil(harness.windows.model(for: harness.pluginID)?.toast, "Not at the covered view's foot")
        XCTAssertEqual(harness.hostToasts, ["Moved"])

        window.isFrontmost = true
        try harness.present(PluginViewHarness.form(title: "First"), toast: "Ready")
        XCTAssertEqual(harness.windows.model(for: harness.pluginID)?.toast, "Ready")
        XCTAssertEqual(harness.hostToasts, ["Moved"])
    }

    func testAViewIsCoveredOnlyByAnAppWindowOverIt() {
        let view = CGRect(x: 800, y: 400, width: 440, height: 200)
        func window(layer: Int, _ rect: CGRect, alpha: Double = 1) -> [String: Any] {
            [kCGWindowLayer as String: layer, kCGWindowAlpha as String: alpha,
             kCGWindowBounds as String: rect.dictionaryRepresentation as NSDictionary]
        }
        let over = CGRect(x: 234, y: 30, width: 1840, height: 1082)
        XCTAssertTrue(PluginViewPanelWindow.isUncovered(view, byWindowsAbove: []))
        XCTAssertFalse(PluginViewPanelWindow.isUncovered(view, byWindowsAbove: [window(layer: 0, over)]),
                       "Another App's ordinary window")
        XCTAssertFalse(PluginViewPanelWindow.isUncovered(view, byWindowsAbove: [window(layer: 3, over)]),
                       "A floating window")
        XCTAssertTrue(PluginViewPanelWindow.isUncovered(view, byWindowsAbove: [window(layer: 0, CGRect(x: 0, y: 0, width: 300, height: 300))]),
                      "A window beside it")
        XCTAssertTrue(PluginViewPanelWindow.isUncovered(view, byWindowsAbove: [window(layer: 0, over, alpha: 0)]),
                      "An invisible window")
        XCTAssertTrue(PluginViewPanelWindow.isUncovered(view, byWindowsAbove: [window(layer: 24, over), window(layer: 25, over)]),
                      "The menu bar and the Host's own toast")
    }
}

final class PluginViewHarness {
    static let fixture = TestRepository.tests
        .appendingPathComponent("Fixtures/ViewGallery.spinnetplugin", isDirectory: true)

    let package: PluginPackage
    var pluginID: PluginID { package.manifest.id }
    var pointer = NSPoint(x: 400, y: 400)
    var frontmost: PluginViewOrigin? = PluginViewOrigin(processIdentifier: 42, name: "TextEdit")
    private(set) var windowsByPlugin: [PluginID: FakePluginViewWindow] = [:]
    private(set) var reports: [String] = []
    private(set) var hostToasts: [String] = []
    private(set) var feedback: [String] = []
    private(set) var events: [HeldEvent] = []
    var stored: [String: JSONValue] = [:]
    var copied: [String] = []
    var opened: [URL] = []
    var inserted: [(String, PluginViewInsertionTarget)] = []
    var insertionFinishesAtOnce: PluginHostServiceError?? = .some(nil)
    var deliveries: [(PluginHostServiceError?) -> Void] = []
    var repairs: [PluginViewRepairRoute] = []
    var grants: Set<PluginCapability> = [.writeClipboard, .openURL, .insertIntoFocusedApp]
    let provider = RecordingSectionProvider()
    var scheduled: [(TimeInterval, () -> Void)] = []
    private(set) var windows: PluginViewWindows!
    private(set) var sessions: PluginViewSessions!
    let pins: PluginViewPins

    init(insertionTargets: InsertionTargetTracker? = nil, declaresHostOperations: Bool = false,
         pins: PluginViewPins = PluginViewPins(defaults: nil), fixture: URL = PluginViewHarness.fixture) throws {
        self.pins = pins
        package = try PluginManifestLoader.load(packageAt: fixture)
        let manifest = package.manifest
        let hostActions = PluginViewHostActions(
            authorize: { [unowned self] service, action in
                guard action.pluginID == manifest.id else { throw PluginHostServiceError.failed("Not its Action") }
                if let capability = service.requiredCapability, !grants.contains(capability) {
                    throw PluginHostServiceError.capabilityDenied(capability)
                }
            },
            manifest: { $0 == manifest.id ? manifest : nil },
            copyText: { [unowned self] in copied.append($0) },
            openURL: { [unowned self] in opened.append($0) },
            insertText: { [unowned self] text, target, finished in
                inserted.append((text, target))
                if let outcome = insertionFinishesAtOnce { finished(outcome) } else { deliveries.append(finished) }
            },
            openPluginSettings: { [unowned self] _ in repairs.append(.pluginSettings) },
            readSettings: { [unowned self] in $0.resolvedSettings(stored: stored) },
            writeSettings: { [unowned self] _, values in stored = values }
        )
        let environment = PluginViewEnvironment(
            hostActions: hostActions,
            sections: provider,
            settingsFields: { $0 == manifest.id ? manifest.settingsFields : [] },
            pluginName: { $0 == manifest.id ? manifest.name : $0.rawValue },
            repair: { [unowned self] route, _ in repairs.append(route) },
            copy: { [unowned self] in copied.append($0) },
            schedule: { [unowned self] delay, operation in scheduled.append((delay, operation)) },
            report: { [unowned self] in reports.append($0) },
            hostToast: { [unowned self] in hostToasts.append($0) },
            insertionTargets: insertionTargets
        )
        windows = PluginViewWindows(
            environment: environment,
            makeWindow: { [unowned self] model in
                let window = FakePluginViewWindow()
                windowsByPlugin[model.session.pluginID] = window
                return window
            },
            pins: pins,
            pointer: { [unowned self] in pointer },
            frontmostApplication: { [unowned self] in frontmost },
            report: { [unowned self] in reports.append($0) }
        )
        sessions = PluginViewSessions(
            renderer: windows,
            runEvent: { [unowned self] action, delivery, _, started, finish in
                events.append(HeldEvent(event: delivery.event, finish: finish, action: action, delivery: delivery))
                started()
            },
            schedule: { _, _ in },
            showFeedback: { [unowned self] in feedback.append($0) },
            readView: { [unowned self] action, view in
                _ = try PluginViewDescription(parsing: view, settingsFields: action.pluginID == pluginID
                                                ? package.manifest.settingsFields : [],
                                              permits: Self.permits(declaresHostOperations))
            },
            permitting: { _ in Self.permits(declaresHostOperations) }
        )
    }

    func window(for pluginID: PluginID? = nil) -> FakePluginViewWindow? {
        let id = pluginID ?? self.pluginID
        return windows.model(for: id) == nil ? nil : windowsByPlugin[id]
    }

    func action(pluginID: PluginID? = nil) throws -> ActionConfiguration {
        let command = try XCTUnwrap(package.manifest.commands.first)
        return try ActionConfiguration(id: ActionID("gallery"), pluginID: pluginID ?? self.pluginID,
                                       command: command, input: .null)
    }

    func present(_ view: JSONValue, pluginID: PluginID? = nil, state: JSONValue = .null, toast: String? = nil) throws {
        var answer: [String: JSONValue] = ["view": view, "state": state]
        if let toast { answer["toast"] = .string(toast) }
        try sessions.actionAnswered(action(pluginID: pluginID), with: .object(answer))
    }

    func finishEvent(with answer: JSONValue) {
        guard let run = events.last else { return XCTFail("No event is running") }
        run.finish(ActionOutcome(actionID: run.action.id, pluginID: run.action.pluginID, title: run.action.title,
                                 terminal: .succeeded(answer)))
    }

    func failEvent(_ category: ActionFailureCategory) {
        guard let run = events.last else { return XCTFail("No event is running") }
        run.finish(ActionOutcome(actionID: run.action.id, pluginID: run.action.pluginID, title: run.action.title,
                                 terminal: .failed(ActionFailure(pluginID: run.action.pluginID, actionID: run.action.id,
                                                                 category: category, message: category.rawValue))))
    }

    static func form(title: String, fields: [JSONValue]? = nil, actions: [JSONValue]? = nil,
                     settings: [String] = []) -> JSONValue {
        var view: [String: JSONValue] = [
            "title": .string(title),
            "form": .object(["fields": .array(fields ?? [
                .object(["key": .string("query"), "kind": .string("text"), "title": .string("Query")])
            ])])
        ]
        if let actions { view["actions"] = .array(actions) }
        if !settings.isEmpty { view["settings"] = .array(settings.map { .object(["key": .string($0)]) }) }
        return .object(view)
    }

    static func detail(sections: [JSONValue], actions: [JSONValue]? = nil) -> JSONValue {
        var view: [String: JSONValue] = ["title": .string("Detail"), "detail": .object(["sections": .array(sections)])]
        if let actions { view["actions"] = .array(actions) }
        return .object(view)
    }
}

struct HeldEvent {
    let event: PluginViewEvent?
    let finish: (ActionOutcome) -> Void
    let action: ActionConfiguration
    var delivery = ViewEventDelivery.actionStart
}

extension PluginViewHarness {
    static func permits(_ includesCurrentMembers: Bool) -> (PluginInterfaceMember) -> Bool {
        { member in includesCurrentMembers && PluginInterfaceContracts.currentMembers.contains(member) }
    }
}

final class FakePluginViewWindow: PluginViewWindow {
    var onResignKey: (() -> Void)?
    var onUserClose: (() -> Void)?
    private(set) var shownNear: [NSPoint] = []
    private(set) var closes = 0
    private(set) var focuses = 0
    var onGeometryChange: ((PluginPanelGeometry) -> Void)?
    private(set) var restored: [PluginPanelGeometry?] = []
    var title = ""
    var floats = false
    var isFrontmost = true
    var resizing: PluginPageResizing?
    var geometry = PluginPanelGeometry(frame: NSRect(x: 0, y: 0, width: 440, height: 160), isUserSized: false)

    func show(near pointer: NSPoint, restoring pinned: PluginPanelGeometry?) {
        shownNear.append(pointer)
        restored.append(pinned)
        if let pinned { geometry = pinned }
    }

    func userChangedGeometry(to geometry: PluginPanelGeometry) {
        self.geometry = geometry
        onGeometryChange?(geometry)
    }
    func focus() { focuses += 1 }
    func close() { closes += 1 }
}

final class RecordingSectionProvider: HostFetchedSectionProvider {
    var onChange: ((PluginViewSession, String) -> Void)?
    private(set) var presented: [[PluginViewSection]] = []
    private(set) var ended: [PluginViewSession] = []
    var states: [String: HostFetchedSectionState] = [:]

    func sectionsPresented(_ sections: [PluginViewSection], in session: PluginViewSession) {
        presented.append(sections)
    }

    func state(ofSection id: String, in session: PluginViewSession) -> HostFetchedSectionState {
        states[id] ?? .loading
    }

    func sessionEnded(_ session: PluginViewSession) { ended.append(session) }
}
