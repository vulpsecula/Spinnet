import AppKit
import Combine
import SpinnetCore

/// The App's name is shown to the user and never given to a Plugin.
final class InsertionTargetTracker: ObservableObject {
    struct Environment {
        var frontmost: () -> InsertionTargetApp?
        var ownProcessIdentifier: pid_t
        var focusedElement: (pid_t) -> AnyHashable?
        var isRunning: (InsertionTargetApp) -> Bool
        var observeActivation: (@escaping () -> Void) -> AnyObject
    }

    @Published private(set) var current: InsertionTargetApp?
    private let environment: Environment
    private var observation: AnyObject?

    init(environment: Environment = .live) {
        self.environment = environment
        current = Self.target(environment.frontmost(), own: environment.ownProcessIdentifier)
        observation = environment.observeActivation { [weak self] in self?.refresh() }
    }

    func refresh() {
        let target = actualTarget()
        if target != current { current = target }
    }

    func capture() -> InsertionTargetCapture {
        .shown(app: current, focus: current.flatMap { environment.focusedElement($0.processIdentifier) })
    }

    func actualTarget() -> InsertionTargetApp? {
        Self.target(environment.frontmost(), own: environment.ownProcessIdentifier)
    }

    func focusedElement(of app: InsertionTargetApp) -> AnyHashable? { environment.focusedElement(app.processIdentifier) }

    func isRunning(_ app: InsertionTargetApp) -> Bool { environment.isRunning(app) }

    private static func target(_ frontmost: InsertionTargetApp?, own: pid_t) -> InsertionTargetApp? {
        guard let frontmost, frontmost.processIdentifier != own else { return nil }
        return frontmost
    }
}

extension InsertionTargetTracker.Environment {
    static var live: InsertionTargetTracker.Environment {
        InsertionTargetTracker.Environment(
            frontmost: { NSWorkspace.shared.frontmostApplication.map(InsertionTargetApp.init) },
            ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
            focusedElement: { HostTextInserter.focusedElement(of: $0) },
            isRunning: { app in
                guard let running = NSRunningApplication(processIdentifier: app.processIdentifier) else { return false }
                return !running.isTerminated && InsertionTargetApp(running).isSameApp(as: app)
            },
            observeActivation: { changed in
                let center = NSWorkspace.shared.notificationCenter
                let tokens = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
                    .map { center.addObserver(forName: $0, object: nil, queue: .main) { _ in changed() } }
                return ObservationTokens(center: center, tokens: tokens)
            }
        )
    }
}

final class ObservationTokens {
    let center: NotificationCenter
    let tokens: [NSObjectProtocol]

    init(center: NotificationCenter, tokens: [NSObjectProtocol]) {
        self.center = center
        self.tokens = tokens
    }

    deinit { tokens.forEach(center.removeObserver) }
}

extension InsertionTargetApp {
    init(_ application: NSRunningApplication) {
        self.init(processIdentifier: application.processIdentifier, bundleIdentifier: application.bundleIdentifier,
                  launchDate: application.launchDate,
                  name: application.localizedName ?? application.bundleIdentifier ?? localized("the App in front"))
    }
}

/// Every insertion path of a View Session must come here: text goes only into
/// the App the Host showed when the user acted, and only while the element
/// focused then still is. `naming: false` gives messages a Plugin's helper may
/// carry.
final class TargetedTextInserter {
    private let tracker: InsertionTargetTracker
    private let inserter: HostTextInserter

    init(tracker: InsertionTargetTracker, inserter: HostTextInserter) {
        self.tracker = tracker
        self.inserter = inserter
    }

    func insert(_ text: String, shown: InsertionTargetCapture, naming: Bool,
                completion: @escaping (InsertionFailure?) -> Void) {
        guard case .shown(let shownApp, let focus) = shown else {
            return completion(.notShown)
        }
        // The App shown follows what is in front, so a mismatch also
        // updates it.
        tracker.refresh()
        guard let front = tracker.actualTarget() else {
            return completion(InsertionFailure(.noTarget, message: naming
                ? localized("Spinnet or no App is in front. Nothing was inserted.")
                : "No App is in front, so nothing was inserted")) // Not localized: a Host Service failure returned to the Plugin
        }
        guard let shownApp else {
            return completion(InsertionFailure(.targetChanged, message: naming
                ? localized("Spinnet showed no App, but \(front.name) is in front. Nothing was inserted.")
                : InsertionFailure.changedWithoutNames.message))
        }
        guard shownApp.isSameApp(as: front) else {
            if !tracker.isRunning(shownApp) {
                return completion(InsertionFailure(.noTarget, message: naming
                    ? localized("\(shownApp.name) has quit. Nothing was inserted.")
                    : "The App Spinnet showed has quit, so nothing was inserted")) // Not localized: a Host Service failure returned to the Plugin
            }
            return completion(InsertionFailure(.targetChanged, message: naming
                ? localized("Spinnet showed \(shownApp.name), but \(front.name) is in front. Nothing was inserted.")
                : InsertionFailure.changedWithoutNames.message))
        }
        // Compared only where Accessibility exposed the element when the
        // user acted; elsewhere the App alone is compared (#69).
        if let focus, tracker.focusedElement(of: front) != focus {
            return completion(InsertionFailure(.targetChanged, message: naming
                ? localized("Focus moved to another field of \(front.name). Nothing was inserted.")
                : "Focus moved to another field of the App, so nothing was inserted")) // Not localized: a Host Service failure returned to the Plugin
        }
        inserter.insert(text, into: .application(front.processIdentifier)) { error in
            completion(error.map { Self.failure($0, in: front, naming: naming) })
        }
    }

    /// `insert`, for a synchronous `selection.replace`: blocks the calling
    /// thread, which must not be the main thread, and throws what the
    /// invocation fails with, naming no App.
    func insertAndWait(_ text: String, shown: InsertionTargetCapture, timeout: TimeInterval = 60) throws {
        guard !Thread.isMainThread else {
            throw PluginHostServiceError.failed("Text cannot be inserted from the main thread")
        }
        let finished = DispatchSemaphore(value: 0)
        let box = FailureBox()
        DispatchQueue.main.async {
            self.insert(text, shown: shown, naming: false) { failure in
                box.failure = failure
                finished.signal()
            }
        }
        guard finished.wait(timeout: .now() + timeout) == .success else {
            throw PluginHostServiceError.insertion(InsertionFailure(.targetUnresponsive, refused: false,
                                                                   message: "Inserting the text took too long")) // Not localized: a Requested Host Operation result returned to the Plugin
        }
        if let failure = box.failure { throw PluginHostServiceError.insertion(failure) }
    }

    private final class FailureBox: @unchecked Sendable {
        var failure: InsertionFailure?
    }

    static func failure(_ error: PluginHostServiceError, in app: InsertionTargetApp, naming: Bool) -> InsertionFailure {
        // Only the Host shows the messages that name the App, in the
        // interface language; a Plugin's helper carries the English ones.
        let name = app.name
        switch error {
        case .systemPermissionDenied:
            return InsertionFailure(.systemPermissionDenied, message: error.description)
        case HostTextInserter.passwordField:
            return InsertionFailure(.secureInput, message: naming
                ? localized("The focused field is a password field. Nothing was inserted.")
                : "The focused field is a password field. Nothing was inserted.") // Not localized: returned to the Plugin
        case HostTextInserter.didNotComeForward:
            return InsertionFailure(.targetUnresponsive, refused: false, message: naming
                ? localized("\(name) did not come to the front. Nothing was inserted.")
                : "The App did not come to the front. Nothing was inserted.") // Not localized: returned to the Plugin
        case HostTextInserter.leftTheFront:
            return InsertionFailure(.targetChanged, refused: false, message: naming
                ? localized("\(name) left the front while the text was typed. Only part of it was inserted.")
                : "The App left the front while the text was typed. Only part of it was inserted.") // Not localized: returned to the Plugin
        case HostTextInserter.notOpen, HostTextInserter.noAppInFront, HostTextInserter.intoItself:
            return InsertionFailure(.noTarget, message: naming
                ? localized("\(name) is not in front. Nothing was inserted.")
                : "The App is not in front. Nothing was inserted.") // Not localized: returned to the Plugin
        default:
            return InsertionFailure(.hostServiceFailed, refused: false, message: error.description)
        }
    }
}
