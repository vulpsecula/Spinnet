import Foundation
import XCTest
@testable import SpinnetCore

final class HostOperationSessionTests: XCTestCase {
    private var clock: ManualClock!
    private var renderer: RecordingRenderer!
    private var runner: HeldEventRunner!
    private var performer: HeldPerformer!
    private var reported: [String] = []
    private var feedback: [String] = []
    private var sessions: PluginViewSessions!

    private static let appA = InsertionTargetApp(processIdentifier: 42, bundleIdentifier: "com.example.a",
                                                 launchDate: Date(timeIntervalSince1970: 1), name: "App A")
    private static let shownA = InsertionTargetCapture.shown(app: appA, focus: nil)

    override func setUp() {
        clock = ManualClock()
        renderer = RecordingRenderer()
        runner = HeldEventRunner()
        performer = HeldPerformer()
        reported = []
        feedback = []
        sessions = PluginViewSessions(
            renderer: renderer, runEvent: runner.run, schedule: clock.schedule,
            showFeedback: { [unowned self] in feedback.append($0) },
            permitting: { _ in { PluginInterfaceContracts.currentMembers.contains($0) } },
            operations: performer,
            reportOperation: { [unowned self] _, message in reported.append(message) }
        )
    }

    func testARequestedInsertionCommitsWithItsAnswerAndRunsAfterIt() throws {
        let session = try start(state: .object(["recent": .array([])]))
        session.send(.submitted(values: .null), insertionTarget: Self.shownA)
        XCTAssertEqual(runner.runs[0].delivery.insertionTarget, Self.shownA, "The invocation knows what was shown")

        let insert = RequestedHostOperation(perform: "selection.replace", input: .object(["text": .string("😀")]),
                                            id: "insert", closesView: true)
        finish(0, view: "picked", state: .object(["recent": .array([.string("😀")])]), operation: insert)

        XCTAssertEqual(session.state, .object(["recent": .array([.string("😀")])]))
        XCTAssertEqual(performer.authorized.map(\.operation), [insert])
        XCTAssertEqual(performer.performed.map(\.operation), [insert])
        XCTAssertEqual(performer.performed.first?.target, Self.shownA)
        XCTAssertEqual(performer.performed.first?.action.commandID, session.action.commandID)
        XCTAssertFalse(session.isEnded, "The view stays until the outcome is known")

        performer.finish(0, .succeeded)

        XCTAssertTrue(session.isEnded)
        XCTAssertEqual(renderer.closes, [.closedByPlugin])
        XCTAssertEqual(runner.runs.count, 1, "Nothing is delivered without notify")
        XCTAssertEqual(reported, [])
    }

    func testARefusedInsertionKeepsTheViewShowsWhyAndIsDeliveredWhenAsked() throws {
        let session = try start(state: .object([:]))
        session.send(.submitted(values: .null), insertionTarget: Self.shownA)
        let insert = RequestedHostOperation(perform: "selection.replace", input: .string("😀"), id: "insert",
                                            closesView: true, notify: true)
        finish(0, view: "picked", state: .object([:]), operation: insert)
        performer.finish(0, .refused(.targetChanged), message: "Spinnet showed App A, but App B is in front. Nothing was inserted.")

        XCTAssertFalse(session.isEnded, "closes_view applies to success only")
        XCTAssertEqual(renderer.presentations.last?.error?.message,
                       "Spinnet showed App A, but App B is in front. Nothing was inserted.")
        XCTAssertEqual(renderer.presentations.last?.error?.category, .insertionTargetChanged)
        XCTAssertEqual(runner.runs.count, 2)
        XCTAssertEqual(runner.runs[1].delivery.event?.json, .object([
            "type": .string("operation_finished"), "operation": .string("insert"), "perform": .string("selection.replace"),
            "outcome": .string("refused"), "reason": .string("target_changed")
        ]))
        XCTAssertEqual(runner.runs[1].delivery.insertionTarget, .notShown)
        XCTAssertEqual(reported, [], "The view showed it")

        finish(1, view: "told", state: .object([:]))
        XCTAssertEqual(renderer.presentations.last?.error?.message,
                       "Spinnet showed App A, but App B is in front. Nothing was inserted.")
        session.send(.submitted(values: .null), insertionTarget: Self.shownA)
        finish(2, view: "again", state: .object([:]))
        XCTAssertNil(renderer.presentations.last?.error, "The user's next gesture moves past it")
    }

    func testARefusedCapabilityRefusesTheWholeAnswer() throws {
        let session = try start(state: .object(["recent": .array([])]))
        performer.refusal = .capabilityDenied(.insertIntoFocusedApp)
        session.send(.submitted(values: .null), insertionTarget: Self.shownA)
        finish(0, view: "changed", state: .object(["recent": .array([.string("😀")])]), toast: "Done",
               operation: RequestedHostOperation(perform: "selection.replace", input: .string("😀"), closesView: true))

        XCTAssertEqual(session.state, .object(["recent": .array([])]))
        XCTAssertEqual(renderer.presentations.last?.view, Self.view("first"))
        XCTAssertEqual(renderer.presentations.last?.error?.category, .capabilityDenied)
        XCTAssertEqual(PluginViewRepairRoute(try XCTUnwrap(renderer.presentations.last?.error)), .pluginSettings)
        XCTAssertEqual(renderer.toasts, [])
        XCTAssertEqual(performer.performed.count, 0)
        XCTAssertFalse(session.isEnded)
    }

    func testOnlyAnAnswerToAGestureMayRequestAnOperation() throws {
        let events: [PluginViewEvent] = [
            .fieldChanged(field: "query", values: .null), .settingChanged(key: "tone", value: .string("warm")),
            .settingsSwapped(first: "a", second: "b"), .sectionDelivered(section: "s", response: .null)
        ]
        for event in events {
            setUp()
            let session = try start()
            session.send(event)
            clock.advance(by: 0.2)
            finish(0, operation: RequestedHostOperation(perform: "selection.replace", input: .string("x")))
            XCTAssertTrue(session.isEnded, "\(event)")
            guard case .failed(let failure)? = renderer.closes.last else { return XCTFail("\(event)") }
            XCTAssertEqual(failure.category, .runtimeProtocolFailed)
            XCTAssertTrue(failure.message.contains("only an answer to a gesture may"), failure.message)
            XCTAssertEqual(performer.authorized.count + performer.performed.count, 0)
        }
    }

    func testAnAnswerToAResultCannotRequestAnother() throws {
        let session = try start()
        session.send(.actionChosen("copy"))
        finish(0, operation: RequestedHostOperation(perform: "clipboard.write", input: .string("♥"), notify: true))
        performer.finish(0, .succeeded)
        finish(1, operation: RequestedHostOperation(perform: "clipboard.write", input: .string("again")))

        XCTAssertTrue(session.isEnded)
        XCTAssertEqual(performer.performed.count, 1)
    }

    func testClosesViewLeavesAPinnedViewOpen() throws {
        renderer.pinned = true
        let session = try start()
        session.send(.submitted(values: .null), insertionTarget: Self.shownA)
        let insert = RequestedHostOperation(perform: "selection.replace", input: .string("😀"), closesView: true)
        finish(0, view: "picked", operation: insert)
        performer.finish(0, .succeeded)
        XCTAssertFalse(session.isEnded, "A pinned view stays open")
        XCTAssertEqual(renderer.closes, [])

        session.perform(RequestedHostOperation(perform: "clipboard.write", input: .string("😀"), closesView: true),
                        insertionTarget: .notShown)
        performer.finish(1, .succeeded)
        XCTAssertFalse(session.isEnded, "A page or item action leaves a pinned view open too")

        renderer.pinned = false
        session.perform(RequestedHostOperation(perform: "clipboard.write", input: .string("😀"), closesView: true),
                        insertionTarget: .notShown)
        performer.finish(2, .succeeded)
        XCTAssertTrue(session.isEnded, "Once unpinned, closes_view closes the view")
        XCTAssertEqual(renderer.closes, [.closedByPlugin])
    }

    func testAnExplicitCloseClosesAPinnedView() throws {
        renderer.pinned = true
        let session = try start()
        session.send(.actionChosen("done"))
        runner.runs[0].finish(.succeeded(.object(["close": .bool(true)])))
        XCTAssertTrue(session.isEnded)
        XCTAssertEqual(renderer.closes, [.closedByPlugin])
    }

    func testGesturesWaitBehindAnOutstandingOperationWhileTypingFlows() throws {
        let session = try start(state: .object(["count": .number(0)]))
        session.send(.submitted(values: .null), insertionTarget: Self.shownA)
        finish(0, view: "one", state: .object(["count": .number(1)]),
               operation: RequestedHostOperation(perform: "selection.replace", input: .string("1")))
        session.send(.submitted(values: .null), insertionTarget: Self.shownA)
        session.send(.fieldChanged(field: "query", values: .object(["query": .string("smi")])))
        clock.advance(by: 0.2)

        XCTAssertEqual(runner.runs.count, 2)
        XCTAssertEqual(runner.runs[1].delivery.event, .fieldChanged(field: "query", values: .object(["query": .string("smi")])),
                       "Typing is dispatched before the first outcome")
        finish(1, view: "typed", state: .object(["count": .number(1)]))
        XCTAssertEqual(runner.runs.count, 2, "The second Return still waits")

        performer.finish(0, .succeeded)

        XCTAssertEqual(runner.runs.count, 3)
        XCTAssertEqual(runner.runs[2].delivery.event, .submitted(values: .null))
        XCTAssertEqual(runner.runs[2].delivery.state, .object(["count": .number(1)]))
        XCTAssertEqual(runner.runs[2].delivery.insertionTarget, Self.shownA)
        finish(2, view: "two", state: .object(["count": .number(2)]),
               operation: RequestedHostOperation(perform: "selection.replace", input: .string("2")))
        XCTAssertEqual(performer.performed.map(\.operation.input), [.string("1"), .string("2")])
    }

    func testALongOperationShowsItsOwnBusyState() throws {
        let session = try start()
        session.send(.actionChosen("copy"))
        finish(0, operation: RequestedHostOperation(perform: "clipboard.write", input: .string("♥")))
        XCTAssertEqual(renderer.presentations.last?.isPerformingOperation, false)
        clock.advance(by: ScriptedActionBudgets.progressDelay)
        XCTAssertEqual(renderer.presentations.last?.isPerformingOperation, true)
        XCTAssertEqual(renderer.presentations.last?.isBusy, false, "Distinct from an event's busy state")
        performer.finish(0, .succeeded)
        XCTAssertEqual(renderer.presentations.last?.isPerformingOperation, false)
        XCTAssertTrue(session.isPerformingOperation == false)
    }

    func testHostProgressIsVisibleImmediatelyClearsAtCompletionAndIgnoresLateUpdates() throws {
        let session = try start()
        session.send(.actionChosen("copy"))
        finish(0, operation: RequestedHostOperation(perform: "clipboard.write", input: .string("one")))
        let progress = performer.progressUpdates[0]
        progress("Reading selected package information…")
        XCTAssertEqual(renderer.presentations.last?.operationProgress, "Reading selected package information…")
        XCTAssertTrue(session.isPerformingOperation)
        XCTAssertFalse(session.isBusy)
        progress("Downloading and verifying example…")
        XCTAssertEqual(renderer.presentations.last?.operationProgress, "Downloading and verifying example…")
        performer.finish(0, .succeeded)
        XCTAssertNil(renderer.presentations.last?.operationProgress)
        XCTAssertFalse(session.isPerformingOperation)
        session.send(.actionChosen("copy"))
        finish(1, operation: RequestedHostOperation(perform: "clipboard.write", input: .string("two")))
        performer.progressUpdates[1]("Preparing a new request…")
        progress("Stale request must not overwrite the new status")
        XCTAssertEqual(renderer.presentations.last?.operationProgress, "Preparing a new request…")
        session.close()
        let count = renderer.presentations.count
        performer.progressUpdates[1]("Closed view must not be presented again")
        XCTAssertEqual(renderer.presentations.count, count)
    }

    func testTheResultIsAnsweredBeforeTheNextGestureAndThenTheSlotFrees() throws {
        for ending in ["answered", "failed", "timed out"] {
            setUp()
            let session = try start(state: .object(["recent": .array([])]))
            session.send(.submitted(values: .null), insertionTarget: Self.shownA)
            finish(0, operation: RequestedHostOperation(perform: "selection.replace", input: .string("😀"), id: "insert",
                                                        notify: true))
            session.send(.actionChosen("favourites"))
            performer.finish(0, .succeeded)

            XCTAssertEqual(runner.runs.count, 2, ending)
            XCTAssertEqual(runner.runs[1].delivery.event,
                           .operationFinished(id: "insert", perform: "selection.replace", outcome: .succeeded))
            var waiter = false
            sessions.whenOperationSlotFree(for: session.pluginID) { waiter = true }
            XCTAssertFalse(waiter, "A Menu start waits too")
            switch ending {
            case "answered": finish(1, view: "noted", state: .object(["recent": .array([.string("😀")])]))
            case "failed": runner.runs[1].finish(.failed(ActionFailure(pluginID: session.pluginID, actionID: ActionID("e"),
                                                                       category: .scriptedActionFailed, message: "boom")))
            default: clock.advance(by: ScriptedActionBudgets.viewEventDeadline)
            }
            XCTAssertTrue(waiter, ending)
            XCTAssertEqual(runner.runs.count, 3, ending)
            XCTAssertEqual(runner.runs[2].delivery.event, .actionChosen("favourites"))
            if ending == "answered" { XCTAssertEqual(runner.runs[2].delivery.state, .object(["recent": .array([.string("😀")])])) }
        }
    }

    func testAnotherCommandHandlingTheViewDoesNotHearTheResult() throws {
        let session = try start()
        session.send(.submitted(values: .null), insertionTarget: Self.shownA)
        finish(0, operation: RequestedHostOperation(perform: "selection.replace", input: .string("x"), notify: true))
        try sessions.actionAnswered(Self.action(command: "example.other"), with: Self.answer(view: "other"))
        performer.finish(0, .refused(.noTarget), message: "No App is in front. Nothing was inserted.")

        XCTAssertEqual(runner.runs.count, 1, "The other Command runs no operation_finished")
        XCTAssertEqual(renderer.presentations.last?.error?.message, "No App is in front. Nothing was inserted.",
                       "The Host shows it in the view the session shows now")
        var free = false
        sessions.whenOperationSlotFree(for: session.pluginID) { free = true }
        XCTAssertTrue(free)
    }

    func testPresentingAgainKeepsAWaitingResultOnlyForTheSameCommand() throws {
        for sameCommand in [true, false] {
            setUp()
            let session = try start()
            session.send(.submitted(values: .null), insertionTarget: Self.shownA)
            finish(0, operation: RequestedHostOperation(perform: "selection.replace", input: .string("x"), notify: true))
            session.send(.fieldChanged(field: "query", values: .null))
            clock.advance(by: 0.2)
            performer.finish(0, .succeeded)
            XCTAssertEqual(runner.runs.count, 2, "The result waits behind the field change")

            try sessions.actionAnswered(Self.action(command: sameCommand ? "example.pick" : "example.other"),
                                        with: Self.answer(view: "again"))

            XCTAssertEqual(runner.runs[1].stopReason, .cancelled)
            var free = false
            sessions.whenOperationSlotFree(for: Self.pluginID) { free = true }
            if sameCommand {
                XCTAssertEqual(runner.runs.count, 3)
                XCTAssertEqual(runner.runs[2].delivery.event,
                               .operationFinished(id: nil, perform: "selection.replace", outcome: .succeeded))
                XCTAssertFalse(free, "The slot is held until the result is answered")
                finish(2)
                sessions.whenOperationSlotFree(for: Self.pluginID) { free = true }
            } else {
                XCTAssertEqual(runner.runs.count, 2, "Another Command does not hear it")
            }
            XCTAssertTrue(free)
        }
    }

    func testAResultBeingAnsweredIsNotReplayedAfterPresentingAgain() throws {
        let session = try start()
        session.send(.submitted(values: .null), insertionTarget: Self.shownA)
        finish(0, operation: RequestedHostOperation(perform: "selection.replace", input: .string("x"), notify: true))
        performer.finish(0, .succeeded)
        XCTAssertEqual(runner.runs.count, 2)
        try sessions.actionAnswered(Self.action(), with: Self.answer(view: "again"))
        XCTAssertEqual(runner.runs[1].stopReason, .cancelled)
        XCTAssertEqual(runner.runs.count, 2)
        var free = false
        sessions.whenOperationSlotFree(for: Self.pluginID) { free = true }
        XCTAssertTrue(free)
    }

    func testEndingTheSessionCancelsARequestThatHasNotStarted() throws {
        for reason in [PluginViewSessionEnd.pluginChanged, .capabilityRevoked, .viewClosed] {
            setUp()
            try sessions.actionAnswered(Self.action(command: "example.copy"),
                                        with: .object(["operation": RequestedHostOperation(perform: "clipboard.write",
                                                                                           input: .string("a")).json]))
            try sessions.actionAnswered(Self.action(), with: .object([
                "view": Self.view("first"), "operation": RequestedHostOperation(perform: "clipboard.write", input: .string("b")).json
            ]))
            XCTAssertEqual(performer.performed.count, 1)

            sessions.end(pluginID: Self.pluginID, because: reason)
            performer.finish(0, .succeeded)

            XCTAssertEqual(performer.performed.map(\.operation.input), [.string("a")], "\(reason): never run")
            XCTAssertEqual(reported.count, reason == .viewClosed ? 0 : 1, "\(reason)")
        }
    }

    func testUpdatingThePluginCancelsAWaitingRequestWithoutAView() throws {
        try sessions.actionAnswered(Self.action(command: "example.copy"),
                                    with: .object(["operation": RequestedHostOperation(perform: "clipboard.write", input: .string("a")).json]))
        try sessions.actionAnswered(Self.action(command: "example.copy"),
                                    with: .object(["operation": RequestedHostOperation(perform: "clipboard.write", input: .string("b")).json]))
        sessions.end(pluginID: Self.pluginID, because: .pluginChanged)
        performer.finish(0, .succeeded)
        XCTAssertEqual(performer.performed.map(\.operation.input), [.string("a")])
        XCTAssertEqual(reported, ["clipboard.write was cancelled: the Plugin was updated, disabled or removed"])
    }

    func testARequestRunningWhenItsViewClosesFinishesAndIsShownByTheHost() throws {
        for outcome in [HostOperationOutcome.succeeded, .failed(.targetUnresponsive)] {
            setUp()
            let session = try start()
            session.send(.submitted(values: .null), insertionTarget: Self.shownA)
            finish(0, operation: RequestedHostOperation(perform: "selection.replace", input: .string("x")))
            session.close()
            performer.finish(0, outcome, message: "Nothing was inserted")

            XCTAssertEqual(runner.runs.count, 1, "Nothing is delivered after the session ended")
            XCTAssertEqual(reported, outcome == .succeeded ? [] : ["Nothing was inserted"])
            var free = false
            sessions.whenOperationSlotFree(for: Self.pluginID) { free = true }
            XCTAssertTrue(free)
        }
    }

    func testALateSecondCompletionIsIgnored() throws {
        let session = try start()
        session.send(.actionChosen("copy"))
        finish(0, operation: RequestedHostOperation(perform: "clipboard.write", input: .string("x"), notify: true))
        performer.finish(0, .succeeded)
        performer.finish(0, .failed(.hostServiceFailed), message: "late")
        XCTAssertEqual(runner.runs.count, 2)
        XCTAssertNil(renderer.presentations.last?.error)
        XCTAssertEqual(reported, [])
    }

    func testARequestWithoutAViewRunsWithNoTargetShownAndIsReportedByTheHost() throws {
        let showed = try sessions.actionAnswered(Self.action(command: "example.stamp"), with: .object([
            "operation": RequestedHostOperation(perform: "selection.replace", input: .string("2026-10-04")).json
        ]))
        XCTAssertTrue(showed, "The Host owns the outcome, so the Action reports no completion of its own")
        XCTAssertEqual(performer.performed.first?.target, .notShown)
        XCTAssertNil(sessions.session(for: Self.pluginID))
        performer.finish(0, .refused(.targetNotShown), message: "Nothing showed where the text would go, so nothing was inserted")
        XCTAssertEqual(reported, ["Nothing showed where the text would go, so nothing was inserted"])
    }

    func testAnActionStartsRequestHasNoTargetShownEvenWithAView() throws {
        try sessions.actionAnswered(Self.action(), with: .object([
            "view": Self.view("first"), "operation": RequestedHostOperation(perform: "selection.replace", input: .string("x")).json
        ]))
        XCTAssertEqual(performer.performed.first?.target, .notShown)
        performer.finish(0, .refused(.targetNotShown), message: "Nothing was inserted")
        XCTAssertEqual(renderer.presentations.last?.error?.message, "Nothing was inserted")
    }

    func testARefusedCapabilityRefusesAnActionsFirstAnswer() throws {
        performer.refusal = .capabilityDenied(.writeClipboard)
        XCTAssertThrowsError(try sessions.actionAnswered(Self.action(), with: .object([
            "view": Self.view("first"), "operation": RequestedHostOperation(perform: "clipboard.write", input: .string("x")).json
        ]))) { XCTAssertEqual($0 as? PluginHostServiceError, .capabilityDenied(.writeClipboard)) }
        XCTAssertNil(sessions.session(for: Self.pluginID))
        XCTAssertEqual(renderer.presentations, [])
        XCTAssertEqual(performer.performed.count, 0)
    }

    func testAnOperationWithoutMembershipIsAProtocolViolation() throws {
        sessions = PluginViewSessions(renderer: renderer, runEvent: runner.run, schedule: clock.schedule,
                                      showFeedback: { _ in }, operations: performer)
        XCTAssertThrowsError(try sessions.actionAnswered(Self.action(), with: .object([
            "operation": RequestedHostOperation(perform: "clipboard.write", input: .string("x")).json
        ]))) {
            XCTAssertEqual($0 as? PluginRuntimeError, .protocolViolation("The script's answer has unknown member operation"))
        }
        XCTAssertEqual(performer.performed.count, 0)
    }

    func testCatalogRefreshEntryExceptionCommitsOnlyForTheDeclaredInterface() throws {
        let value: JSONValue = .object(["page": .object(["id": .string("catalog"), "title": .string("Catalog"), "content": .array([
            .object(["kind": .string("text"), "id": .string("status"), "text": .string("Updating…")])])]),
            "operation": RequestedHostOperation(perform: "tools.startTask", input: .object(["tool": .string("homebrew"), "operation": .string("refreshCatalog")])).json])
        for optedIn in [false, true] {
            setUp()
            sessions = PluginViewSessions(renderer: renderer, runEvent: runner.run, schedule: clock.schedule, showFeedback: { _ in },
                permitting: { _ in { member in member != HomebrewCatalogRefresh.member || optedIn } }, operations: performer)
            if optedIn {
                XCTAssertTrue(try sessions.actionAnswered(Self.action(), with: value))
                XCTAssertEqual(performer.performed.count, 1)
                XCTAssertEqual(performer.performed.first?.operation.input.value(atPointer: "/operation"), .string("refreshCatalog"))
            } else {
                XCTAssertThrowsError(try sessions.actionAnswered(Self.action(), with: value))
                XCTAssertTrue(performer.performed.isEmpty)
            }
        }
    }

    func testCatalogConsentRefusalKeepsItsPageAndDeliversTheFallbackOutcome() throws {
        for fromPage in [false, true] {
            setUp()
            sessions = PluginViewSessions(renderer: renderer, runEvent: runner.run, schedule: clock.schedule, showFeedback: { _ in },
                permitting: { _ in { _ in true } }, operations: performer)
            performer.refusal = .capabilityDenied(.runReviewedToolTasks)
            let operation = RequestedHostOperation(perform: "tools.startTask", input: .object(["tool": .string("homebrew"), "operation": .string("refreshCatalog")]), id: "catalog", notify: true)
            let answer: JSONValue = .object(["page": .object(["id": .string("catalog"), "title": .string("Catalog"), "content": .array([
                .object(["kind": .string("text"), "id": .string("status"), "text": .string("Updating…")])])]), "operation": operation.json])
            if fromPage {
                let session = try start()
                session.send(.called, insertionTarget: .notShown)
                runner.runs[0].finish(.succeeded(answer))
            } else { XCTAssertTrue(try sessions.actionAnswered(Self.action(), with: answer)) }
            XCTAssertEqual(performer.performed.count, 1, "Authorization belongs to the performer for catalog refresh only")
            performer.finish(0, .refused(.capabilityDenied))
            XCTAssertEqual(sessions.session(for: Self.pluginID)?.page?.id, "catalog")
            XCTAssertEqual(runner.runs.last?.delivery.event, .operationFinished(id: "catalog", perform: "tools.startTask", outcome: .refused(.capabilityDenied)))
        }
    }

    private static let pluginID = PluginID("com.example.operations")

    @discardableResult
    private func start(state: JSONValue = .null) throws -> PluginViewSession {
        try sessions.actionAnswered(Self.action(), with: Self.answer(view: "first", state: state))
        return try XCTUnwrap(sessions.session(for: Self.pluginID))
    }

    private func finish(_ index: Int, view: String? = nil, state: JSONValue = .null, toast: String? = nil,
                        operation: RequestedHostOperation? = nil) {
        var members: [String: JSONValue] = [:]
        if let view { members["view"] = Self.view(view); members["state"] = state }
        if let toast { members["toast"] = .string(toast) }
        if let operation { members["operation"] = operation.json }
        runner.runs[index].finish(.succeeded(.object(members)))
    }

    private static func action(command: String = "example.pick") throws -> ActionConfiguration {
        try ActionConfiguration(id: ActionID(command), pluginID: pluginID,
                                command: CommandDeclaration(id: CommandID(command), title: "Pick",
                                                            execution: .javascript, script: "pick.js"),
                                input: .null)
    }

    private static func view(_ title: String) -> JSONValue { .object(["title": .string(title)]) }

    private static func answer(view title: String, state: JSONValue = .null) -> JSONValue {
        .object(["view": view(title), "state": state])
    }
}

final class HeldPerformer: HostOperationPerformer {
    struct Performed {
        let operation: RequestedHostOperation
        let action: ActionConfiguration
        let target: InsertionTargetCapture
        let completion: (HostOperationResult) -> Void
    }

    var refusal: PluginHostServiceError?
    private(set) var authorized: [(operation: RequestedHostOperation, action: ActionConfiguration)] = []
    private(set) var performed: [Performed] = []
    private(set) var progressUpdates: [(String) -> Void] = []

    func authorize(_ operation: RequestedHostOperation, for action: ActionConfiguration) throws {
        if let refusal { throw refusal }
        authorized.append((operation, action))
    }

    func perform(_ operation: RequestedHostOperation, for action: ActionConfiguration, target: InsertionTargetCapture,
                 accepted: AcceptedHostOperationTarget, completion: @escaping (HostOperationResult) -> Void) {
        performed.append(Performed(operation: operation, action: action, target: target, completion: completion))
    }

    func perform(_ operation: RequestedHostOperation, for action: ActionConfiguration, target: InsertionTargetCapture,
                 accepted: AcceptedHostOperationTarget, progress: @escaping (String) -> Void,
                 completion: @escaping (HostOperationResult) -> Void) {
        progressUpdates.append(progress)
        perform(operation, for: action, target: target, accepted: accepted, completion: completion)
    }

    func finish(_ index: Int, _ outcome: HostOperationOutcome, message: String? = nil) {
        performed[index].completion(HostOperationResult(outcome, message: message))
    }
}
