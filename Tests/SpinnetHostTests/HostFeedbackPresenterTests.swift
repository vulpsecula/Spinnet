import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class HostFeedbackPresenterTests: XCTestCase {
    private var timers: [(TimeInterval, () -> Void)] = []
    private let screen = FocusedWindowScreen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                             visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805))

    private func makePresenter(repair: ((ActionRepair, PluginID) -> Void)? = nil) -> HostFeedbackPresenter {
        _ = NSApplication.shared
        timers = []
        return HostFeedbackPresenter(schedule: { [unowned self] delay, work in timers.append((delay, work)) },
                                     placement: HostFeedbackPlacement(screens: { [screen] in [screen] },
                                                                      pointer: { NSPoint(x: 500, y: 500) }),
                                     repair: repair)
    }

    private func action(_ title: String = "Run", plugin: String = "test.plugin") throws -> ActionConfiguration {
        try ActionConfiguration(id: ActionID("visible-action"), pluginID: PluginID(plugin),
            command: CommandDeclaration(id: CommandID("run"), title: title, execution: .javascript, script: "run.js"),
            input: .null)
    }

    private func failed(_ action: ActionConfiguration, _ category: ActionFailureCategory,
                        _ message: String = "secret diagnostic") -> ActionOutcome {
        ActionOutcome(actionID: action.id, pluginID: action.pluginID, title: action.title,
                      terminal: .failed(ActionFailure(pluginID: action.pluginID, actionID: action.id,
                                                      category: category, message: message)))
    }

    private func succeeded(_ action: ActionConfiguration) -> ActionOutcome {
        ActionOutcome(actionID: action.id, pluginID: action.pluginID, title: action.title, terminal: .succeeded(.null))
    }

    func testARunningActionShowsItsTitleASpinnerAndCancelAtTheScreensFootWithoutFocus() throws {
        let presenter = makePresenter()
        defer { presenter.dismiss() }
        var cancelled = false
        presenter.showProgress(for: try action("Maximise Window")) { cancelled = true }

        let chip = presenter.presentedChip
        XCTAssertEqual(chip.text, "Maximise Window", "The Menu Item title, no Plugin identifier")
        XCTAssertTrue(chip.showsSpinner)
        XCTAssertNil(chip.reason)
        let cancel = try XCTUnwrap(chip.actionControl)
        XCTAssertEqual(cancel.accessibilityLabel(), "Cancel Action")
        XCTAssertFalse(cancel.acceptsFirstResponder)
        XCTAssertEqual(chip.intrinsicContentSize.height, 32, "DESIGN.md: a one-line chip is 32 high")
        let shown = presenter.presentation
        XCTAssertTrue(shown.presentationSnapshot.isVisible)
        XCTAssertTrue(shown.takesClicks)
        XCTAssertFalse(shown.canTakeFocus, "The chip takes no focus")
        XCTAssertEqual(shown.presentationSnapshot.frame.midX, screen.visibleFrame.midX, accuracy: 1)
        XCTAssertEqual(shown.presentationSnapshot.frame.minY, screen.visibleFrame.minY + HostFeedbackPlacement.bottomInset)
        XCTAssertTrue(timers.isEmpty, "A running Action stays until it ends")
        cancel.performClick(nil)
        XCTAssertTrue(cancelled)
    }

    func testAQuickSuccessShowsNothing() throws {
        let presenter = makePresenter()
        var dismissed = 0
        presenter.onDismiss = { dismissed += 1 }
        presenter.showOutcome(succeeded(try action()), retry: nil)
        XCTAssertFalse(presenter.presentationSnapshot.isVisible)
        XCTAssertEqual(dismissed, 1)
    }

    func testASuccessThatShowedASpinnerEndsWithACheckForOneAndAHalfSeconds() throws {
        let presenter = makePresenter()
        let run = try action("Upgrade")
        var dismissed = 0
        presenter.showProgress(for: run) {}
        presenter.onDismiss = { dismissed += 1 }
        presenter.showOutcome(succeeded(run), retry: nil)
        XCTAssertEqual(presenter.presentationSnapshot.message, "Upgrade finished")
        XCTAssertEqual(presenter.presentedChip.symbolName, "checkmark.circle.fill")
        XCTAssertFalse(presenter.presentedChip.showsSpinner)
        XCTAssertNil(presenter.presentedChip.actionControl)
        XCTAssertFalse(presenter.presentation.takesClicks)
        XCTAssertEqual(timers.map(\.0), [1.5])
        timers[0].1()
        XCTAssertFalse(presenter.presentationSnapshot.isVisible)
        XCTAssertEqual(dismissed, 1)
    }

    func testAFailureSaysWhatFailedAndWhyInHostWordsAndStaysLongerWithRetry() throws {
        let presenter = makePresenter()
        defer { presenter.dismiss() }
        let run = try action("Maximise Window", plugin: "com.spinnet.window-position")
        var retries = 0
        presenter.showOutcome(failed(run, .hostServiceFailed, "Host Service is unavailable: No focused window"),
                              retry: { retries += 1 })
        let chip = presenter.presentedChip
        XCTAssertEqual(chip.text, "Maximise Window failed")
        XCTAssertEqual(chip.reason, "No window is in front.")
        XCTAssertFalse(presenter.presentationSnapshot.message.contains("com.spinnet"))
        XCTAssertFalse(presenter.presentationSnapshot.message.contains("host_service"))
        XCTAssertEqual(chip.symbolName, "exclamationmark.triangle")
        XCTAssertEqual(chip.intrinsicContentSize.height, 52, "A reason line makes the chip 52 high")
        XCTAssertEqual(chip.layer?.cornerRadius, 14)
        let retry = try XCTUnwrap(chip.actionControl)
        XCTAssertEqual(retry.accessibilityLabel(), "Retry Action")
        XCTAssertEqual(timers.map(\.0), [6])
        retry.performClick(nil)
        XCTAssertEqual(retries, 1)

        presenter.showOutcome(failed(run, .scriptedActionFailed), retry: nil)
        XCTAssertEqual(presenter.presentedChip.reason, "Its Plugin reported a problem.")
        XCTAssertFalse(presenter.presentationSnapshot.message.contains("secret"))
        XCTAssertNil(presenter.presentedChip.actionControl)
        XCTAssertEqual(timers.map(\.0), [6, 3])
    }

    func testACancelledActionEndsQuietly() throws {
        let presenter = makePresenter()
        let run = try action()
        presenter.showProgress(for: run) {}
        presenter.showOutcome(failed(run, .cancelled), retry: {})
        XCTAssertFalse(presenter.presentationSnapshot.isVisible)
    }

    func testExternalAppFailuresKeepTheirHostAuthoredRepairs() throws {
        let presenter = makePresenter()
        defer { presenter.dismiss() }
        let run = try action("Translate", plugin: "com.spinnet.bob")
        let repairs: [(ActionFailureCategory, String)] = [
            (.automationPermissionDenied,
             "Allow Spinnet to control Bob in System Settings > Privacy & Security > Automation, then try again"),
            (.externalAppMissing, "Install Bob to use Bob Commands"),
            (.externalAppOperationUnsupported,
             "This Bob version does not support the requested operation; update Bob and try again")
        ]
        for (category, repair) in repairs {
            presenter.showOutcome(failed(run, category, repair))
            XCTAssertEqual(presenter.presentationSnapshot.message, "Translate failed\n\(repair).")
        }
    }

    func testAnUnavailableActionSaysWhatItNeeds() throws {
        let run = try action()
        guard case .failed(let failure) = HostActionRunner(executor: AppKitHostCommandExecutor()).invoke(run, using: PluginRegistry()).terminal else {
            return XCTFail("An Action without its Plugin ran")
        }
        XCTAssertEqual(failure.unavailable, .pluginMissing)
        XCTAssertEqual(HostFailureWording.reason(for: failure), "Plugin is not registered.")
        XCTAssertEqual(HostFailureWording.reason(for: ActionFailure(
            pluginID: run.pluginID, actionID: run.id, category: .commandUnavailable,
            message: "", unavailable: .systemPermissionDenied)), "Enable Accessibility in Privacy & Permissions.")
    }

    func testEveryFailureCategoryReadsInHostWords() {
        for category in ActionFailureCategory.allCases {
            let reason = HostFailureWording.reason(for: ActionFailure(
                pluginID: PluginID("com.example.secret"), actionID: ActionID("a"), category: category,
                message: "boom: code 42"))
            XCTAssertFalse(reason.contains("com.example"), "\(category)")
            XCTAssertFalse(reason.contains(category.rawValue) && category.rawValue.contains("_"), "\(category)")
            XCTAssertFalse(reason.contains("42") && ![.automationPermissionDenied, .externalAppMissing,
                                                       .externalAppOperationUnsupported].contains(category), "\(category)")
            XCTAssertTrue(reason.hasSuffix("."), "\(category): \(reason)")
        }
    }

    private func reason(ofScriptFailing error: PluginHostServiceError) throws -> String {
        let run = try action()
        let raised = PluginRuntimeError.hostServiceFailed(error.localizedDescription)
        return HostFailureWording.reason(for: ActionFailure(pluginID: run.pluginID, actionID: run.id,
                                                            category: raised.failureCategory, message: raised.localizedDescription))
    }

    func testAScriptedActionSaysTheSameReasonAsAHostCommand() throws {
        let reasons: [(PluginHostServiceError, String)] = [
            (.unavailable("The focused window is in full screen; leave full screen before choosing a layout"),
             "The window in front is in full screen."),
            (.unavailable("The focused window cannot be moved or resized"), "The window in front cannot be moved or resized."),
            (.appScriptAvailability(.notRunning), "The External App is not running"),
            (.nothingToRestore, "Spinnet has not moved this window."),
            (.failed("Focused application has no readable text selection (cannotComplete)"), "The selected text could not be read."),
            (.insertion(.notShown), "The App is not in front. Nothing was inserted."),
            (.tool(.missing), "Homebrew was not found."),
            (.pathNotFound("The local file or folder does not exist"), "The file or folder does not exist.")
        ]
        for (error, words) in reasons {
            XCTAssertEqual(try reason(ofScriptFailing: error), words)
            XCTAssertEqual(HostFailureWording.hostReason(error.localizedDescription), words)
        }
        XCTAssertEqual(try reason(ofScriptFailing: .failed("boom")), "Spinnet could not do it.")
    }

    func testAnAppsOwnErrorTextIsNotShown() {
        XCTAssertEqual(HostFailureWording.hostReason("Plugin Host Service failed: " + AppReportedFailure.lead + "Can’t get secret.txt"),
                       "The App reported a problem.")
        XCTAssertEqual(HostFailureWording.hostReason("Host Service failed: The request to private.example failed"),
                       "The network request failed.")
    }

    /// Reasons that only a defect in Spinnet itself can raise, or that never
    /// reach Action feedback.
    private static let unworded: Set<String> = [
        "Host Services", "Screen capture", "Text cannot be inserted from the main thread",
        "The Action is not one of this Plugin's Commands", "The effect had no current owner when accepted"
    ]

    func testEveryReasonAHostServiceFailsWithHasWords() throws {
        let services = LocalizedSurfaces.hostSources.appendingPathComponent("Services")
        let raised = try NSRegularExpression(pattern: #"Error\.(?:unavailable|failed|pathNotFound)\(\s*"([^"\\]+)""#)
        var found = 0
        for file in try FileManager.default.contentsOfDirectory(at: services, includingPropertiesForKeys: nil)
        where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in raised.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                let reason = String(source[try XCTUnwrap(Range(match.range(at: 1), in: source))])
                found += 1
                guard !Self.unworded.contains(reason), HostFailureWording.hostReason(reason) == nil else { continue }
                XCTFail("\(file.lastPathComponent) fails with \"\(reason)\", which a toast would show as \"Spinnet could not do it.\"; "
                    + "word it in HostFailureWording.hostReason, or list it in unworded if no user can cause it")
            }
        }
        XCTAssertGreaterThan(found, 40)
    }

    func testAFailureTheUserCanPutRightOffersTheWayThereInPlaceOfRetry() throws {
        var opened: [(ActionRepair, PluginID)] = []
        let presenter = makePresenter { opened.append(($0, $1)) }
        defer { presenter.dismiss() }
        let run = try action("Translate", plugin: "com.spinnet.bob")
        var retries = 0

        presenter.showOutcome(failed(run, .automationPermissionDenied, "Allow Spinnet to control Bob"), retry: { retries += 1 })
        let button = try XCTUnwrap(presenter.presentedChip.actionControl)
        XCTAssertEqual(button.accessibilityLabel(), "Open Automation Settings")
        XCTAssertEqual(timers.map(\.0), [6])
        button.performClick(nil)
        XCTAssertEqual(opened.map(\.0), [.automationSettings])
        XCTAssertEqual(opened.map(\.1), [run.pluginID])
        XCTAssertEqual(retries, 0)
        XCTAssertFalse(presenter.presentationSnapshot.isVisible, "The toast goes once its button is used")

        presenter.showOutcome(failed(run, .scriptedActionFailed), retry: { retries += 1 })
        XCTAssertEqual(presenter.presentedChip.actionControl?.accessibilityLabel(), "Retry Action")
    }

    func testEachUnavailableReasonLeadsToWhereItIsPutRight() {
        func repair(_ reason: ActionUnavailableReason?, _ category: ActionFailureCategory = .commandUnavailable) -> ActionRepair? {
            ActionRepair(ActionFailure(pluginID: PluginID("test.plugin"), actionID: ActionID("a"), category: category,
                                       message: "", unavailable: reason))
        }
        XCTAssertEqual(repair(.pluginSettingsIncomplete), .pluginSettings)
        XCTAssertEqual(repair(.systemPermissionDenied), .privacyAndPermissions)
        XCTAssertEqual(repair(.externalAppNotRunning("Bob")), .openApp("Bob"))
        XCTAssertEqual(ActionRepair.openApp("Bob").title, "Open Bob")
        XCTAssertNil(repair(.pluginMissing))
        XCTAssertEqual(repair(nil, .capabilityDenied), .pluginSettings)
        XCTAssertEqual(repair(nil, .systemPermissionDenied), .privacyAndPermissions)
        XCTAssertEqual(repair(nil, .automationPermissionDenied), .automationSettings)
        XCTAssertNil(repair(nil, .hostServiceFailed), "Nothing to put right: Retry stays")
    }

    func testAMessageCanOfferWhatToDoAboutIt() throws {
        let presenter = makePresenter()
        defer { presenter.dismiss() }
        var added = 0
        presenter.showMessage("Slot 3 is empty", button: "Add Menu Item") { added += 1 }
        XCTAssertEqual(presenter.presentationSnapshot.message, "Slot 3 is empty")
        XCTAssertEqual(timers.map(\.0), [6])
        XCTAssertFalse(presenter.presentation.canTakeFocus)
        try XCTUnwrap(presenter.presentedChip.actionControl).performClick(nil)
        XCTAssertEqual(added, 1)
        XCTAssertFalse(presenter.presentationSnapshot.isVisible)
    }

    func testAMessageIsOneLineInTheSameChip() throws {
        let presenter = makePresenter()
        defer { presenter.dismiss() }
        presenter.showMessage("Slot 3 is empty")
        XCTAssertEqual(presenter.presentationSnapshot.message, "Slot 3 is empty")
        XCTAssertFalse(presenter.presentation.takesClicks)
        XCTAssertEqual(timers.map(\.0), [3])
    }
}
