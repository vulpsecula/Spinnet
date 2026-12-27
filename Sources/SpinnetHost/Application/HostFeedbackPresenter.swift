import AppKit
import SpinnetWindowing
import SpinnetCore

final class HostFeedbackPresenter: HostActionFeedback {
    static let successDuration: TimeInterval = 1.5

    var onDismiss: (() -> Void)?
    private let actionTitle: (ActionConfiguration) -> String
    private let repair: ((ActionRepair, PluginID) -> Void)?
    private let chip: HostToastPresenter
    private let displayDuration: TimeInterval
    private var showedProgress = false

    init(displayDuration: TimeInterval = 3,
         schedule: @escaping HostToastPresenter.Schedule = { delay, operation in
             DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: operation)
         },
         placement: HostFeedbackPlacement = HostFeedbackPlacement(),
         repair: ((ActionRepair, PluginID) -> Void)? = nil,
         actionTitle: @escaping (ActionConfiguration) -> String = { $0.title }) {
        self.displayDuration = displayDuration
        self.repair = repair
        self.actionTitle = actionTitle
        chip = HostToastPresenter(displayDuration: displayDuration, accessibilityLabel: localized("Spinnet feedback"),
                                  placement: placement, schedule: schedule)
        chip.onTimeout = { [weak self] in self?.finish() }
    }

    func showProgress(for action: ActionConfiguration, cancel: @escaping () -> Void) {
        showedProgress = true
        chip.present(for: nil) { chip in
            chip.isActionFeedback = true
            chip.text = actionTitle(action)
            chip.symbolName = nil
            chip.showsSpinner = true
            chip.setAction(localized("Cancel"), accessibilityLabel: localized("Cancel Action"), perform: cancel)
        }
    }

    func showOutcome(_ outcome: ActionOutcome, retry: (() -> Void)? = nil) {
        switch outcome.terminal {
        case .succeeded:
            guard showedProgress else { return dismiss() }
            chip.present(for: Self.successDuration) { chip in
                chip.isActionFeedback = true
                chip.text = localized("\(outcome.title) finished")
                chip.symbolName = "checkmark.circle.fill"
            }
        case .failed(let failure):
            guard failure.category != .cancelled else { return dismiss() }
            let route = repair == nil ? nil : ActionRepair(failure)
            chip.present(for: route == nil && retry == nil ? displayDuration : 2 * displayDuration) { chip in
                chip.isActionFeedback = true
                chip.text = localized("\(outcome.title) failed")
                chip.reason = HostFailureWording.reason(for: failure)
                chip.symbolName = "exclamationmark.triangle"
                if let route {
                    chip.setAction(route.title, accessibilityLabel: route.accessibilityLabel) { [weak self] in
                        self?.dismiss()
                        self?.repair?(route, failure.pluginID)
                    }
                } else if let retry {
                    chip.setAction(localized("Retry"), accessibilityLabel: localized("Retry Action"), perform: retry)
                }
            }
        }
    }

    func showMessage(_ message: String) {
        chip.present(for: displayDuration) { chip in
            chip.text = message
            chip.symbolName = HostToastChip.symbol(for: message)
        }
    }

    func showMessage(_ message: String, button: String, perform: @escaping () -> Void) {
        chip.present(for: 2 * displayDuration) { chip in
            chip.text = message
            chip.symbolName = HostToastChip.symbol(for: message)
            chip.setAction(button) { [weak self] in
                self?.dismiss()
                perform()
            }
        }
    }

    func showMessage(_ title: String, reason: String?) {
        chip.present(for: displayDuration) { chip in
            chip.isActionFeedback = reason != nil
            chip.text = title
            chip.reason = reason
            chip.symbolName = reason == nil ? HostToastChip.symbol(for: title) : nil
        }
    }

    func dismiss() {
        chip.dismiss()
        finish()
    }

    private func finish() {
        showedProgress = false
        let done = onDismiss
        onDismiss = nil
        done?()
    }

    var presentationSnapshot: (message: String, isVisible: Bool) {
        let shown = chip.shownChip
        return ([shown.text, shown.reason].compactMap { $0 }.joined(separator: "\n"), chip.presentationSnapshot.isVisible)
    }

    var presentedChip: HostToastChip { chip.shownChip }
    var presentation: HostToastPresenter { chip }
}

enum HostFailureWording {
    static func reason(for failure: ActionFailure) -> String {
        if let unavailable = failure.unavailable { return sentence(unavailable.localizedDescription) }
        switch failure.category {
        case .automationPermissionDenied, .externalAppMissing, .externalAppOperationUnsupported:
            return sentence(failure.message)
        case .cancelled:
            return localized("It was cancelled.")
        case .timedOut:
            return localized("It took too long and was stopped.")
        case .capabilityDenied:
            return localized("Its Plugin is not allowed to do this.")
        case .systemPermissionDenied:
            return localized("Spinnet needs a permission in System Settings.")
        case .insertionTargetChanged:
            return localized("Another App came to the front.")
        case .helperCrashed, .helperTerminated, .helperUnavailable, .runtimeProtocolFailed:
            return localized("Its Plugin stopped responding.")
        case .invalidConfiguration:
            return localized("Its Menu Item is set up wrongly.")
        case .commandUnavailable, .hostCommandFailed, .hostServiceFailed:
            return hostReason(failure.message) ?? localized("Spinnet could not do it.")
        case .scriptedActionFailed, .unknown:
            return localized("Its Plugin reported a problem.")
        }
    }

    static func reason(forOperationMessage message: String) -> String {
        if message == PluginRuntimeError.timedOut.description { return localized("It took too long and was stopped.") }
        return hostReason(message) ?? localized("Its Plugin reported a problem.")
    }

    static func hostReason(_ message: String) -> String? {
        let reason = FailureMessagePrefix.removingAll(from: message)
        switch reason {
        case "The Current App changed. Run the Action again.": // Not localized: a failure-record reason, matched
            return localized("The Current App changed. Run the Action again.")
        case "The External App is not running": // Not localized: a failure-record reason, matched
            return localized("The External App is not running")
        case "Run the Action to allow Automation access": // Not localized: a failure-record reason, matched
            return localized("Run the Action to allow Automation access")
        case "No focused window", "Focused window": // Not localized: failure-record reasons, matched
            return localized("No window is in front.")
        case "The focused window cannot be moved or resized", "The focused window does not report its frame": // Not localized: failure-record reasons, matched
            return localized("The window in front cannot be moved or resized.")
        case "The focused window did not accept the new frame": // Not localized: a failure-record reason, matched
            return localized("The window in front did not move.")
        case "The focused window changed after it was read": // Not localized: a failure-record reason, matched
            return localized("Another window came to the front.")
        case "The focused window cannot enter or leave full screen", // Not localized: a failure-record reason, matched
             "The focused window did not change its full screen state": // Not localized: failure-record reasons, matched
            return localized("The window in front cannot change full screen.")
        case "The focused window is in full screen; leave full screen before choosing a layout": // Not localized: a failure-record reason, matched
            return localized("The window in front is in full screen.")
        case "The focused window belongs to Spinnet": return localized("Spinnet's own windows cannot be pinned.") // Not localized: the matched failure-record reason
        case "Too many windows are pinned": return localized("Unpin another window first.") // Not localized: the matched failure-record reason
        case "The focused window cannot be captured": return localized("The window in front cannot be pinned.") // Not localized: the matched failure-record reason
        case "The App cannot open this URL": return localized("The App cannot open this URL") // Not localized: the matched failure-record reason
        case "The URL could not be opened", // Not localized: failure-record reasons, matched
             "The link could not be opened": return localized("The link could not be opened.") // Not localized: the matched failure-record reason
        case "The application is not available": return localized("The App is not available.") // Not localized: the matched failure-record reason
        case "The file is not available": return localized("The file is not available.") // Not localized: the matched failure-record reason
        case PluginFileOpening.refusal: return localized("Plugins cannot open files in Terminal and other Apps that run commands.")
        case "The folder is not available", // Not localized: failure-record reasons, matched
             "The folder does not exist": return localized("The folder is not available.") // Not localized: the matched failure-record reason
        case "The keyboard shortcut could not be sent": return localized("The keyboard shortcut could not be sent.") // Not localized: the matched failure-record reason
        case "The macOS Service could not be invoked": return localized("The macOS Service could not be run.") // Not localized: the matched failure-record reason
        case "The Shortcut could not be invoked": return localized("The Shortcut could not be run.") // Not localized: the matched failure-record reason
        case "The clipboard could not be updated", // Not localized: failure-record reasons, matched
             "Clipboard could not be updated": return localized("The clipboard could not be updated.") // Not localized: the matched failure-record reason
        case "The clipboard could not be pasted": return localized("The clipboard could not be pasted.") // Not localized: the matched failure-record reason
        case "The selection could not be cut": return localized("The selection could not be cut.") // Not localized: the matched failure-record reason
        case PluginHostServiceError.nothingToRestoreReason:
            return localized("Spinnet has not moved this window.")
        case "No display is available": // Not localized: failure-record reasons, matched
            return localized("No display is available.")
        case "Selected text could not be read", // Not localized: failure-record reasons, matched
             "Selected text is unavailable from the Host": // Not localized: failure-record reasons, matched
            return localized("The selected text could not be read.")
        case "The local file or folder could not be opened": // Not localized: failure-record reasons, matched
            return localized("The file or folder could not be opened.")
        case "The local file or folder does not exist": // Not localized: failure-record reasons, matched
            return localized("The file or folder does not exist.")
        case "The Open or Save panel did not show Go to Folder", // Not localized: failure-record reasons, matched
             "The Open or Save panel did not go to the folder": // Not localized: failure-record reasons, matched
            return localized("The Open or Save panel did not go to the folder.")
        case "The keyboard events could not be created": // Not localized: failure-record reasons, matched
            return localized("Spinnet could not type into the App.")
        case "No App is in front to insert into", // Not localized: failure-record reasons, matched
             "Spinnet does not insert text into itself", // Not localized: failure-record reasons, matched
             "The App to insert into is no longer open", // Not localized: failure-record reasons, matched
             "No App is in front, so nothing was inserted", // Not localized: failure-record reasons, matched
             "The App Spinnet showed has quit, so nothing was inserted", // Not localized: failure-record reasons, matched
             "The App is not in front. Nothing was inserted.", // Not localized: failure-record reasons, matched
             InsertionFailure.notShown.message:
            return localized("The App is not in front. Nothing was inserted.")
        case "The App to insert into did not come to the front; nothing was inserted", // Not localized: failure-record reasons, matched
             "The App did not come to the front. Nothing was inserted.": // Not localized: failure-record reasons, matched
            return localized("The App did not come to the front. Nothing was inserted.")
        case "A screenshot is already in progress": // Not localized: failure-record reasons, matched
            return localized("A screenshot is already in progress.")
        case "The request timed out": // Not localized: failure-record reasons, matched
            return localized("The request took too long.")
        case "The credential could not be read from the Keychain", // Not localized: failure-record reasons, matched
             "The stored credential is not valid text": // Not localized: failure-record reasons, matched
            return localized("The saved key could not be read from the Keychain.")
        case "Plugin Storage could not be read", // Not localized: failure-record reasons, matched
             "A Plugin Storage value could not be read", // Not localized: failure-record reasons, matched
             "Plugin Storage could not be changed", // Not localized: failure-record reasons, matched
             "Plugin Storage could not be written": // Not localized: failure-record reasons, matched
            return localized("Its Plugin's saved data could not be read or changed.")
        case "The Plugin is no longer active", // Not localized: failure-record reasons, matched
             "The Plugin is no longer installed", // Not localized: failure-record reasons, matched
             "The Plugin or its Command is no longer available", // Not localized: failure-record reasons, matched
             "The accepted Plugin registration is no longer current", // Not localized: failure-record reasons, matched
             "Command is no longer registered": // Not localized: failure-record reasons, matched
            return localized("Its Plugin was removed or updated. Run the Action again.")
        case "Connect the External App in Plugin Settings before using this Command": // Not localized: failure-record reasons, matched
            return localized("Connect the App in the Plugin's Settings first.")
        case "App Script sandbox could not be entered", // Not localized: failure-record reasons, matched
             "App Script runner returned an invalid answer", // Not localized: failure-record reasons, matched
             "App Script runner ended unexpectedly", // Not localized: failure-record reasons, matched
             "Invalid App Script answer": // Not localized: failure-record reasons, matched
            return localized("Spinnet could not control the App.")
        case ReviewedToolFailure.missing.message:
            return localized("Homebrew was not found.")
        case ReviewedToolFailure.timedOut.message:
            return localized("Homebrew took too long.")
        case ReviewedToolFailure.failed.message,
             ReviewedToolFailure.outputTooLarge.message:
            return localized("Homebrew could not finish.")
        case ReviewedToolFailure.busy.message:
            return localized("Homebrew is busy with another Task.")
        case "The App left the front before its panel went to the folder": // Not localized: a failure-record reason, matched
            return localized("Another App came to the front.")
        case "The focused field is a password field; nothing was inserted", // Not localized: failure-record reasons, matched
             "The focused field is a password field. Nothing was inserted.": // Not localized: a failure-record reason, matched
            return localized("The focused field is a password field. Nothing was inserted.")
        case "The App to insert into left the front while the text was typed; only part of it was inserted", // Not localized: failure-record reasons, matched
             "The App left the front while the text was typed. Only part of it was inserted.": // Not localized: failure-record reasons, matched
            return localized("The App left the front. Only part of the text was inserted.")
        case "The capture could not be read", // Not localized: failure-record reasons, matched
             "The capture could not be saved as JPEG": // Not localized: failure-record reasons, matched
            return localized("The screenshot could not be saved.")
        case "The previous clipboard contents could not be restored": // Not localized: a failure-record reason, matched
            return localized("The previous clipboard could not be restored.")
        case "Inserting the text took too long": // Not localized: a failure-record reason, matched
            return localized("It took too long and was stopped.")
        case localized("Automation permission could not be checked. Try connecting again."):
            return reason
        default: return openEndedReason(reason)
        }
    }

    /// Reasons that end in a code, a host or an App's own words, which are not shown.
    private static func openEndedReason(_ reason: String) -> String? {
        if reason.hasPrefix(AppReportedFailure.lead) { return localized("The App reported a problem.") }
        if reason.hasPrefix("Focused application ") { return localized("The selected text could not be read.") } // Not localized: a failure-record reason, matched
        if reason.hasPrefix("The request to ") || reason.hasPrefix("The server ") { // Not localized: failure-record reasons, matched
            return localized("The network request failed.")
        }
        return nil
    }

    private static func sentence(_ text: String) -> String {
        text.hasSuffix(".") ? text : text + "." // Not localized: punctuation
    }
}
