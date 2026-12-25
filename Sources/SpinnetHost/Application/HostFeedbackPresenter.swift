import AppKit
import SpinnetWindowing
import SpinnetCore

/// An Action's feedback, in the toast's inverse chip at the bottom centre of
/// the screen the Command acted on, else the pointer's. It
/// never opens a window and never takes focus. A running Action shows a
/// spinner, its Menu Item title and Cancel once it has run half a second; a
/// quick success shows nothing, and one that showed the spinner ends with a
/// check for 1.5 s. A failure says what failed and why in Host words and
/// stays 3 s, or 6 s with a button: the way to what must be put right, else
/// Retry.
final class HostFeedbackPresenter: HostActionFeedback {
    /// How long a finished Action that showed a spinner keeps its check.
    static let successDuration: TimeInterval = 1.5

    var onDismiss: (() -> Void)?
    private let actionTitle: (ActionConfiguration) -> String
    private let repair: ((ActionRepair, PluginID) -> Void)?
    private let chip: HostToastPresenter
    private let displayDuration: TimeInterval
    private var showedProgress = false

    /// `displayDuration` is how long a failure or a message stays; one with a
    /// button stays twice as long.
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
            // The user asked for it: nothing failed.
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

    /// One line of Host feedback.
    func showMessage(_ message: String) {
        chip.present(for: displayDuration) { chip in
            chip.text = message
            chip.symbolName = HostToastChip.symbol(for: message)
        }
    }

    /// One line of Host feedback with what the user can do about it, such as
    /// "Slot 3 is empty" with Add Menu Item.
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

    /// A title with a reason line under it, such as an Operation's outcome
    /// that no view shows.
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

    /// The chip as shown, for tests.
    var presentedChip: HostToastChip { chip.shownChip }
    var presentation: HostToastPresenter { chip }
}

/// Says why an Action failed in Host words, never with an identifier or an
/// error code. Host-authored repairs and Host Command reasons are kept;
/// anything a Plugin wrote stays in the Action failure record.
enum HostFailureWording {
    static func reason(for failure: ActionFailure) -> String {
        // As the Menu says it, with the repair.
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

    /// An Operation's failure that reached no view carries only its record's
    /// message.
    static func reason(forOperationMessage message: String) -> String {
        if message == PluginRuntimeError.timedOut.description { return localized("It took too long and was stopped.") }
        return hostReason(message) ?? localized("Its Plugin reported a problem.")
    }

    /// The prefixes Host Command and Host Service errors put before their
    /// reason in the failure record.
    private static let prefixes = [
        "Host Command is unavailable: ", "Host Command failed: ", // Not localized: failure-record prefixes, matched and removed
        "Host Service is unavailable: ", "Host Service failed: " // Not localized: failure-record prefixes, matched and removed
    ]

    /// A Host-authored reason, as the user reads it.
    static func hostReason(_ message: String) -> String? {
        var reason = message
        for prefix in prefixes where reason.hasPrefix(prefix) {
            reason.removeFirst(prefix.count)
        }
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
        case "The App cannot open this URL": return localized("The App cannot open this URL") // Not localized: the matched failure-record reason
        case "The URL could not be opened": return localized("The link could not be opened.") // Not localized: the matched failure-record reason
        case "The application is not available": return localized("The App is not available.") // Not localized: the matched failure-record reason
        case "The file is not available": return localized("The file is not available.") // Not localized: the matched failure-record reason
        case PluginFileOpening.refusal: return localized("Plugins cannot open files in Terminal and other Apps that run commands.")
        case "The folder is not available": return localized("The folder is not available.") // Not localized: the matched failure-record reason
        case "The keyboard shortcut could not be sent": return localized("The keyboard shortcut could not be sent.") // Not localized: the matched failure-record reason
        case "The macOS Service could not be invoked": return localized("The macOS Service could not be run.") // Not localized: the matched failure-record reason
        case "The Shortcut could not be invoked": return localized("The Shortcut could not be run.") // Not localized: the matched failure-record reason
        case "The clipboard could not be updated": return localized("The clipboard could not be updated.") // Not localized: the matched failure-record reason
        case "The clipboard could not be pasted": return localized("The clipboard could not be pasted.") // Not localized: the matched failure-record reason
        case "The selection could not be cut": return localized("The selection could not be cut.") // Not localized: the matched failure-record reason
        default: return nil
        }
    }

    private static func sentence(_ text: String) -> String {
        text.hasSuffix(".") ? text : text + "." // Not localized: punctuation
    }
}
