import Foundation

public enum CurrentAppAddition {
    public static let frontmostID = "apps.frontmost"
    public static let quitID = "apps.quit"
    public static let closeID = "apps.close"
    public static let exitIDs = [quitID, closeID]

    public static let members: [PluginInterfaceMember] = [
        .hostService(frontmostID), .request(quitID), .standardAction(quitID), .request(closeID), .standardAction(closeID)
    ]

    public static let capabilities: [PluginCapability] = [.readFrontmostApp, .quitFrontmostApp]
}

public enum AppExit: String, CaseIterable, Hashable {
    case close
    case quit
    case forceQuit = "force_quit"

    public var menuKey: String? {
        switch self {
        case .close: return "W"
        case .quit: return "Q"
        case .forceQuit: return nil
        }
    }

    public var isMenuItem: Bool { menuKey != nil }
}

public enum AppExitDelivery: Hashable {
    case delivered
    case notOffered
    case failed
}

/// Process ID, bundle identifier and launch date identify the App together: a
/// process ID can be reused. The name is never given to a Plugin.
public struct RunningAppIdentity: Hashable {
    public let processIdentifier: Int32
    public let bundleIdentifier: String?
    public let launchDate: Date?
    public let name: String

    public init(processIdentifier: Int32, bundleIdentifier: String?, launchDate: Date?, name: String) {
        self.processIdentifier = processIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.launchDate = launchDate
        self.name = name
    }

    /// Whether the Host can tell this App from a later process that reuses
    /// its ID: it has a launch date, or for an App Launch Services did not
    /// start (such as Finder) its process's start time, which the Host gives
    /// as `launchDate`. Without either the Host neither names nor ends it.
    public var isComplete: Bool { launchDate != nil }

    /// The same running App, whatever it is called now. An incomplete
    /// identity is the same as no App, not even itself.
    public func isSameApp(as other: RunningAppIdentity) -> Bool {
        isComplete && other.isComplete && processIdentifier == other.processIdentifier
            && bundleIdentifier == other.bundleIdentifier && launchDate == other.launchDate
    }
}

public struct RunningAppFacts: Hashable {
    public let identity: RunningAppIdentity
    public let isRegular: Bool

    public init(identity: RunningAppIdentity, isRegular: Bool) {
        self.identity = identity
        self.isRegular = isRegular
    }
}

public enum AppExitPolicy {
    public static func isEligible(_ facts: RunningAppFacts, ownProcessIdentifier: Int32) -> Bool {
        facts.identity.processIdentifier != ownProcessIdentifier && facts.isRegular
    }

    public static func exits(for facts: RunningAppFacts, menu: Set<AppExit>, ownProcessIdentifier: Int32) -> [AppExit] {
        guard isEligible(facts, ownProcessIdentifier: ownProcessIdentifier) else { return [] }
        return AppExit.allCases.filter { $0.isMenuItem ? menu.contains($0) : true }
    }
}

/// `frontmost` must answer on any thread, without waiting on the main thread.
public protocol RunningApps: AnyObject {
    var ownProcessIdentifier: Int32 { get }
    func frontmost() -> RunningAppFacts?
    func facts(of app: RunningAppIdentity) -> RunningAppFacts?
    /// Messages the App, so never call it on the main thread.
    func menuExits(of app: RunningAppIdentity) throws -> Set<AppExit>
    func perform(_ exit: AppExit, on app: RunningAppIdentity) throws -> AppExitDelivery
    func observeTerminations(_ terminated: @escaping (RunningAppIdentity) -> Void)
}

public extension RunningApps {
    func appInFront() -> RunningAppFacts? {
        guard let facts = frontmost(), facts.identity.processIdentifier != ownProcessIdentifier,
              facts.identity.isComplete else { return nil }
        return facts
    }
}

public final class AppTargets {
    public static let maximumPerPlugin = 16
    public static let prefix = "app_"
    public static let length = prefix.count + 32
    public static let maximumTextLength = 256

    private struct Entry {
        let target: String
        let identity: RunningAppIdentity
    }

    private let lock = NSLock()
    private var entries: [PluginID: [Entry]] = [:]
    private let makeTarget: () -> String

    public init(makeTarget: @escaping () -> String = AppTargets.randomTarget) {
        self.makeTarget = makeTarget
    }

    public static func randomTarget() -> String {
        prefix + (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased().prefix(32)
    }

    public static func isWellFormed(_ text: String) -> Bool {
        guard text.count == length, text.hasPrefix(prefix) else { return false }
        return text.dropFirst(prefix.count).unicodeScalars.allSatisfy {
            ("0"..."9").contains($0) || ("a"..."f").contains($0)
        }
    }

    public func forgetTerminatedApps(of apps: RunningApps) {
        apps.observeTerminations { [weak self] in self?.forget($0) }
    }

    public func target(naming app: RunningAppIdentity, for plugin: PluginID) -> String? {
        guard app.isComplete else { return nil }
        lock.lock()
        defer { lock.unlock() }
        var held = entries[plugin] ?? []
        if let index = held.firstIndex(where: { $0.identity.isSameApp(as: app) }) {
            let entry = held.remove(at: index)
            held.append(entry)
            entries[plugin] = held
            return entry.target
        }
        var target = makeTarget()
        while held.contains(where: { $0.target == target }) { target = makeTarget() }
        held.append(Entry(target: target, identity: app))
        if held.count > Self.maximumPerPlugin { held.removeFirst(held.count - Self.maximumPerPlugin) }
        entries[plugin] = held
        return target
    }

    public func app(for target: String, of plugin: PluginID) -> RunningAppIdentity? {
        lock.lock()
        defer { lock.unlock() }
        return entries[plugin]?.first { $0.target == target }?.identity
    }

    public func forget(_ plugin: PluginID) {
        lock.lock()
        entries[plugin] = nil
        lock.unlock()
    }

    public func forget(_ app: RunningAppIdentity) {
        lock.lock()
        for (plugin, held) in entries {
            entries[plugin] = held.filter { !$0.identity.isSameApp(as: app) }
        }
        lock.unlock()
    }

    public func count(for plugin: PluginID) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return entries[plugin]?.count ?? 0
    }

    public func identifyFrontmost(of apps: RunningApps, for plugin: PluginID) -> JSONValue {
        guard let facts = apps.appInFront(), let target = target(naming: facts.identity, for: plugin) else {
            return .null
        }
        let own = apps.ownProcessIdentifier
        let menu = AppExitPolicy.isEligible(facts, ownProcessIdentifier: own)
            ? (try? apps.menuExits(of: facts.identity)) ?? [] : []
        return .object([
            "target": .string(target),
            "name": .string(String(facts.identity.name.prefix(Self.maximumTextLength))),
            "bundle_id": facts.identity.bundleIdentifier.map { .string(String($0.prefix(Self.maximumTextLength))) }
                ?? .null,
            "exits": .array(AppExitPolicy.exits(for: facts, menu: menu, ownProcessIdentifier: own)
                .map { .string($0.rawValue) })
        ])
    }
}

public struct AppExitRequest: Equatable {
    public let target: String?
    public let exit: AppExit

    public init(target: String? = nil, exit: AppExit = .quit) {
        self.target = target
        self.exit = exit
    }

    public init(perform: String, input: JSONValue) throws {
        let members: [String]
        switch perform {
        case CurrentAppAddition.quitID: members = ["target", "force"]
        case CurrentAppAddition.closeID: members = ["target"]
        default: throw PluginHostServiceError.invalidInput("\(perform) performs no exit of an App")
        }
        let base: AppExit = perform == CurrentAppAddition.closeID ? .close : .quit
        switch input {
        case .null:
            self.init(exit: base)
        case .object(let given):
            if let unknown = given.keys.sorted().first(where: { !members.contains($0) }) {
                throw PluginHostServiceError.invalidInput("\(perform) takes no input member \(unknown)")
            }
            var target: String?
            switch given["target"] {
            case nil: break
            case .string(let text)? where AppTargets.isWellFormed(text): target = text
            default:
                throw PluginHostServiceError.invalidInput("\(perform)'s target is an App Target apps.frontmost gave")
            }
            var force = false
            switch given["force"] {
            case nil: break
            case .bool(let value)?: force = value
            default: throw PluginHostServiceError.invalidInput("\(perform)'s force is true or false")
            }
            self.init(target: target, exit: force ? .forceQuit : base)
        default:
            throw PluginHostServiceError.invalidInput(
                "\(perform)'s input is null or an object of \(members.joined(separator: " and "))")
        }
    }
}

public struct HostConfirmation: Equatable {
    public let titleText: HostText
    public let messageText: [HostText]
    public let confirmTitleText: HostText
    public var title: String { titleText.english }
    public var message: String { HostText.englishSentences(messageText) }
    public var confirmTitle: String { confirmTitleText.english }
    public let isDestructive: Bool
    public let details: HostConfirmationDetails?
    public let appTarget: RunningAppIdentity?
    public let appExit: AppExit?
    public let usesRefusedFill: Bool

    public init(title: HostText, message: [HostText], confirmTitle: HostText, isDestructive: Bool,
                details: HostConfirmationDetails? = nil, appTarget: RunningAppIdentity? = nil,
                usesRefusedFill: Bool? = nil, appExit: AppExit? = nil) {
        titleText = title
        messageText = message
        confirmTitleText = confirmTitle
        self.isDestructive = isDestructive
        self.details = details
        self.appTarget = appTarget
        self.appExit = appExit
        self.usesRefusedFill = usesRefusedFill ?? isDestructive
    }

    public init(title: String, message: String, confirmTitle: String, isDestructive: Bool, details: HostConfirmationDetails? = nil) {
        self.init(title: .verbatim(title), message: message.isEmpty ? [] : [.verbatim(message)],
                  confirmTitle: .verbatim(confirmTitle), isDestructive: isDestructive, details: details)
    }

    public func with(details: HostConfirmationDetails?) -> HostConfirmation {
        HostConfirmation(title: titleText, message: messageText, confirmTitle: confirmTitleText,
                         isDestructive: isDestructive, details: details, appTarget: appTarget, usesRefusedFill: usesRefusedFill, appExit: appExit)
    }

    public static let expiry: TimeInterval = 60

    public static func exit(_ exit: AppExit, of app: String, requestedBy plugin: String,
                            target: RunningAppIdentity? = nil) -> HostConfirmation {
        let app = HostText.verbatim(app), plugin = HostText.verbatim(plugin)
        switch exit {
        case .close:
            return HostConfirmation(
                title: HostText("Close %@'s Front Window?", app),
                message: [HostText("%@ asks Spinnet to close the front window of %@, as its Close menu item (⌘W) does.", plugin, app),
                          HostText("%@ may ask you to save your changes first.", app)],
                confirmTitle: HostText("Close"), isDestructive: true, appTarget: target, usesRefusedFill: false)
        case .quit:
            return HostConfirmation(
                title: HostText("Quit %@?", app),
                message: [HostText("%@ asks Spinnet to quit %@, as its Quit menu item (⌘Q) does.", plugin, app),
                          HostText("%@ may ask you to save your changes first.", app)],
                confirmTitle: HostText("Quit"), isDestructive: true, appTarget: target, usesRefusedFill: false, appExit: .quit)
        case .forceQuit:
            return HostConfirmation(
                title: HostText("Force Quit %@?", app),
                message: [HostText("%@ asks Spinnet to force quit %@.", plugin, app),
                          HostText("Any unsaved changes in %@ will be lost.", app)],
                confirmTitle: HostText("Force Quit"), isDestructive: true, appTarget: target)
        }
    }
}

public enum HostConfirmationAnswer: Equatable {
    case confirmed
    case declined
}

public protocol HostConfirming: AnyObject {
    func confirm(_ confirmation: HostConfirmation, for action: ActionConfiguration,
                 answer: @escaping (HostConfirmationAnswer) -> Void) -> () -> Void
}

/// Reading an App's menu and pressing its item message the App, which may be
/// slow, so both run away from the executor (`detach`). Authority and the App's
/// identity are checked again before acting, and nothing is ever retargeted.
public final class AppExitPerformer {
    public typealias Schedule = (TimeInterval, @escaping () -> Void) -> Void
    public typealias Detach = (_ work: @escaping () -> Void, _ then: @escaping () -> Void) -> Void

    private struct Operation {
        let serial: Int
        let plugin: PluginID
        let action: ActionConfiguration
        let exit: AppExit
        let app: RunningAppIdentity
        let pluginName: String
        let asks: Bool
        let authorize: () throws -> Void
        let completion: (HostOperationResult) -> Void
        var dismiss: (() -> Void)?

        var confirmation: HostConfirmation { .exit(exit, of: app.name, requestedBy: pluginName, target: app) }
    }

    private let apps: RunningApps
    private let targets: AppTargets
    private let confirmations: HostConfirming
    private let schedule: Schedule
    private let detach: Detach
    private var serials = 0
    private var checking: [Operation] = []
    private var pending: [Operation] = []
    private var showing: Int?

    public init(apps: RunningApps, targets: AppTargets, confirmations: HostConfirming, schedule: @escaping Schedule,
                detach: @escaping Detach = { work, then in work(); then() }) {
        self.apps = apps
        self.targets = targets
        self.confirmations = confirmations
        self.schedule = schedule
        self.detach = detach
    }

    public func isConfirming(_ plugin: PluginID) -> Bool { pending.contains { $0.plugin == plugin } }

    public func isShowing(_ plugin: PluginID) -> Bool {
        pending.contains { $0.serial == showing && $0.plugin == plugin }
    }

    public func accept(_ request: AppExitRequest) -> AcceptedHostOperationTarget {
        .appInFront(apps.appInFront()?.identity)
    }

    public func perform(_ request: AppExitRequest, accepted: AcceptedHostOperationTarget,
                        for action: ActionConfiguration, pluginName: String,
                        authorize: @escaping () throws -> Void, completion: @escaping (HostOperationResult) -> Void) {
        let accepted = accepted == .none ? accept(request) : accepted
        let facts: RunningAppFacts
        switch resolve(request, accepted: accepted, for: action.pluginID) {
        case .refused(let refusal): return completion(refusal)
        case .resolved(let resolved): facts = resolved
        }
        guard AppExitPolicy.isEligible(facts, ownProcessIdentifier: apps.ownProcessIdentifier) else {
            return completion(Self.protected(facts.identity, from: request.exit))
        }
        var wasInFront = false
        if case .appInFront(let front?) = accepted { wasInFront = front.isSameApp(as: facts.identity) }
        serials += 1
        let operation = Operation(serial: serials, plugin: action.pluginID, action: action, exit: request.exit,
                                  app: facts.identity, pluginName: pluginName,
                                  asks: request.exit == .forceQuit || !wasInFront,
                                  authorize: authorize, completion: completion)
        guard operation.exit.isMenuItem else { return proceed(operation) }
        checking.append(operation)
        var offered: Result<Set<AppExit>, Error> = .success([])
        detach({ [apps] in
            offered = Result { try apps.menuExits(of: operation.app) }
        }, { [weak self] in
            // Its owner may have ended while the menu was read.
            guard let self, let index = self.checking.firstIndex(where: { $0.serial == operation.serial }) else { return }
            self.checking.remove(at: index)
            switch offered {
            case .failure(let error): operation.completion(Self.refusal(error, of: operation.exit))
            case .success(let menu) where !menu.contains(operation.exit):
                operation.completion(Self.notOffered(operation.exit, by: operation.app))
            case .success: self.proceed(operation)
            }
        })
    }

    public func abandon(_ plugin: PluginID, because reason: PluginViewSessionEnd) {
        let message = { (exit: AppExit) in
            reason == .viewClosed ? nil : "Nothing was \(exit == .close ? "closed" : "quit"): \(reason.explanation)"
        }
        if let index = checking.firstIndex(where: { $0.plugin == plugin }) {
            let cancelled = checking.remove(at: index)
            return cancelled.completion(HostOperationResult(.cancelled, message: message(cancelled.exit)))
        }
        guard let waiting = pending.first(where: { $0.plugin == plugin }) else { return }
        end(waiting.serial, with: HostOperationResult(.cancelled, message: message(waiting.exit)))
    }

    private func proceed(_ operation: Operation) {
        guard operation.asks else { return execute(operation) }
        pending.append(operation)
        showNext()
    }

    private func showNext() {
        guard showing == nil, let next = pending.first else { return }
        let serial = next.serial
        showing = serial
        let dismiss = confirmations.confirm(next.confirmation, for: next.action) { [weak self] answer in
            self?.answered(serial, answer)
        }
        // The confirmation may have been answered while it was drawn.
        guard showing == serial, let index = pending.firstIndex(where: { $0.serial == serial }) else { return }
        pending[index].dismiss = dismiss
        schedule(HostConfirmation.expiry) { [weak self] in
            guard let self, self.showing == serial else { return }
            self.end(serial, with: HostOperationResult(
                .expired, message: "The confirmation to \(next.exit.phrase(next.app.name)) went unanswered"))
        }
    }

    private func answered(_ serial: Int, _ answer: HostConfirmationAnswer) {
        guard showing == serial, let index = pending.firstIndex(where: { $0.serial == serial }) else { return }
        switch answer {
        case .declined: end(serial, with: HostOperationResult(.declined), dismissing: false)
        case .confirmed:
            let confirmed = pending.remove(at: index)
            showing = nil
            execute(confirmed)
            showNext()
        }
    }

    private func end(_ serial: Int, with result: HostOperationResult, dismissing: Bool = true) {
        guard let index = pending.firstIndex(where: { $0.serial == serial }) else { return }
        let ended = pending.remove(at: index)
        if showing == serial {
            showing = nil
            if dismissing { ended.dismiss?() }
        }
        ended.completion(result)
        showNext()
    }

    private enum Resolution {
        case resolved(RunningAppFacts)
        case refused(HostOperationResult)
    }

    private func resolve(_ request: AppExitRequest, accepted: AcceptedHostOperationTarget,
                         for plugin: PluginID) -> Resolution {
        let app: RunningAppIdentity
        if let target = request.target {
            guard let named = targets.app(for: target, of: plugin) else {
                return .refused(HostOperationResult(.refused(.noTarget),
                                                    message: "The App the Plugin named is no longer one it may act on"))
            }
            app = named
        } else {
            guard case .appInFront(let front?) = accepted else {
                return .refused(HostOperationResult(.refused(.noTarget), message: "Spinnet or no App was in front"))
            }
            app = front
        }
        guard let facts = apps.facts(of: app) else {
            targets.forget(app)
            return .refused(HostOperationResult(.refused(.noTarget), message: "\(app.name) has quit"))
        }
        return .resolved(facts)
    }

    /// At once, or after the user confirmed: authority and identity again,
    /// then, away from the executor, exactly the App resolved, its menu item
    /// found again for Close and Quit.
    private func execute(_ operation: Operation) {
        do {
            try operation.authorize()
        } catch {
            return operation.completion(.refusal(error))
        }
        let app = operation.app
        guard let facts = apps.facts(of: app) else {
            targets.forget(app)
            return operation.completion(HostOperationResult(
                .refused(.noTarget), message: "\(app.name) quit before Spinnet could \(operation.exit.phrase(app.name))"))
        }
        guard AppExitPolicy.isEligible(facts, ownProcessIdentifier: apps.ownProcessIdentifier) else {
            return operation.completion(Self.protected(app, from: operation.exit))
        }
        var delivery: Result<AppExitDelivery, Error> = .success(.failed)
        detach({ [apps] in
            delivery = Result { try apps.perform(operation.exit, on: app) }
        }, { [targets] in
            switch delivery {
            case .success(.delivered):
                if operation.exit == .forceQuit { targets.forget(app) }
                operation.completion(HostOperationResult(.succeeded))
            case .success(.notOffered):
                operation.completion(Self.notOffered(operation.exit, by: app))
            case .success(.failed):
                operation.completion(HostOperationResult(
                    .failed(.hostServiceFailed), message: "Spinnet could not \(operation.exit.phrase(app.name))"))
            case .failure(let error):
                operation.completion(Self.refusal(error, of: operation.exit))
            }
        })
    }

    private static func protected(_ app: RunningAppIdentity, from exit: AppExit) -> HostOperationResult {
        HostOperationResult(.refused(.targetProtected), message: "Spinnet does not \(exit.phrase(app.name))")
    }

    private static func notOffered(_ exit: AppExit, by app: RunningAppIdentity) -> HostOperationResult {
        HostOperationResult(.refused(.targetProtected),
                            message: "\(app.name) has no enabled \(exit.menuItemTitle) menu item (⌘\(exit.menuKey ?? ""))")
    }

    private static func refusal(_ error: Error, of exit: AppExit) -> HostOperationResult {
        guard case PluginHostServiceError.systemPermissionDenied(let permission)? = error as? PluginHostServiceError else {
            return .refusal(error)
        }
        return HostOperationResult(
            .refused(.systemPermissionDenied),
            message: "Spinnet needs \(permission.title) to \(exit.verb) an App as its \(exit.menuItemTitle) menu item does. "
                + "Allow Spinnet in System Settings > Privacy & Security > \(permission.title)")
    }
}

extension AppExit {
    var verb: String {
        switch self {
        case .close: return "close a window of"
        case .quit: return "quit"
        case .forceQuit: return "force quit"
        }
    }

    func phrase(_ app: String) -> String {
        switch self {
        case .close: return "close the front window of \(app)"
        case .quit: return "quit \(app)"
        case .forceQuit: return "force quit \(app)"
        }
    }

    var menuItemTitle: String {
        switch self {
        case .close: return "Close"
        case .quit: return "Quit"
        case .forceQuit: return "Force Quit"
        }
    }
}
