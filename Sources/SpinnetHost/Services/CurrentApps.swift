import AppKit
import SpinnetWindowing
import ApplicationServices
import SpinnetCore

protocol RunningApplication: AnyObject {
    var processIdentifier: pid_t { get }
    var bundleIdentifier: String? { get }
    var launchDate: Date? { get }
    var processStartDate: Date? { get }
    var localizedName: String? { get }
    var bundleURL: URL? { get }
    var activationPolicy: NSApplication.ActivationPolicy { get }
    var isTerminated: Bool { get }
    func forceTerminate() -> Bool
}

extension NSRunningApplication: RunningApplication {
    var processStartDate: Date? { DesktopRunningApps.processStartDate(of: processIdentifier) }
}

extension DesktopRunningApps {
    static func processStartDate(of processIdentifier: pid_t) -> Date? {
        guard processIdentifier > 0 else { return nil }
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, processIdentifier]
        guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0, size > 0,
              info.kp_proc.p_pid == processIdentifier else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
    }

    struct MenuItem {
        var commandCharacter: String?
        var commandModifiers: Int?
        var isEnabled: Bool
        var press: () -> MenuPress
    }

    enum MenuPress {
        case pressed
        /// The App took the message but did not answer within its bound, as
        /// when the item's action shows a save dialog before it returns.
        case noReply
        case failed
    }
}

struct CurrentApp: Equatable {
    let identity: RunningAppIdentity
    let bundleURL: URL?

    var bundleIdentifier: String? { identity.bundleIdentifier }
    var name: String { identity.name }
    var appBundleIdentifier: AppBundleIdentifier? { AppBundleIdentifier(validating: bundleIdentifier) }
}

/// An App is matched by process ID, bundle identifier and launch date (or its
/// process's start time when Launch Services did not launch it, as for Finder),
/// so a reused process ID never matches. The main thread keeps the App in front
/// current from activation notifications, so a Host Service reads it from any
/// thread without waiting; menus are read on the calling thread and must never
/// hop to the main thread.
final class DesktopRunningApps: RunningApps {
    struct Environment {
        var frontmost: () -> RunningApplication?
        var application: (pid_t) -> RunningApplication?
        var ownProcessIdentifier: pid_t
        var observe: (_ activated: @escaping () -> Void,
                      _ terminated: @escaping (RunningApplication) -> Void) -> AnyObject
        var isAccessibilityTrusted: () -> Bool
        var menuItems: (pid_t) -> [DesktopRunningApps.MenuItem]?
    }

    private let environment: Environment
    private let lock = NSLock()
    private var front: RunningApplication?
    private var terminationObservers: [(RunningAppIdentity) -> Void] = []
    private var observation: AnyObject?

    /// Made on the main thread.
    init(environment: Environment = .live) {
        self.environment = environment
        front = environment.frontmost()
        observation = environment.observe({ [weak self] in self?.refreshFront() },
                                          { [weak self] in self?.terminated($0) })
    }

    var ownProcessIdentifier: Int32 { environment.ownProcessIdentifier }

    func frontmost() -> RunningAppFacts? {
        lock.lock()
        let front = front
        lock.unlock()
        return front.flatMap(Self.facts)
    }

    func facts(of app: RunningAppIdentity) -> RunningAppFacts? {
        running(app).flatMap(Self.facts)
    }

    /// Called on the main thread. Read from the desktop when the Menu is
    /// invoked: the last activation notice may still be on its way.
    func currentApp() -> CurrentApp? {
        refreshFront()
        guard let facts = appInFront() else { return nil }
        return CurrentApp(identity: facts.identity, bundleURL: running(facts.identity)?.bundleURL)
    }

    func menuExits(of app: RunningAppIdentity) throws -> Set<AppExit> {
        try requireAccessibility()
        guard let running = running(app), let items = environment.menuItems(running.processIdentifier) else { return [] }
        return Set(AppExit.allCases.filter { Self.item(for: $0, in: items) != nil })
    }

    func perform(_ exit: AppExit, on app: RunningAppIdentity) throws -> AppExitDelivery {
        if exit.isMenuItem { try requireAccessibility() }
        guard let running = running(app) else { return .failed }
        guard exit.isMenuItem else { return running.forceTerminate() ? .delivered : .failed }
        // Found again now: the item may have gone since it was offered.
        guard let item = environment.menuItems(running.processIdentifier).flatMap({ Self.item(for: exit, in: $0) }) else {
            return .notOffered
        }
        switch item.press() {
        case .pressed, .noReply: return .delivered
        case .failed: return .failed
        }
    }

    func observeTerminations(_ terminated: @escaping (RunningAppIdentity) -> Void) {
        lock.lock()
        terminationObservers.append(terminated)
        lock.unlock()
    }

    static func item(for exit: AppExit, in items: [MenuItem]) -> MenuItem? {
        guard let key = exit.menuKey else { return nil }
        return items.first { $0.isEnabled && $0.commandModifiers == 0 && $0.commandCharacter?.uppercased() == key }
    }

    private func requireAccessibility() throws {
        guard environment.isAccessibilityTrusted() else {
            throw PluginHostServiceError.systemPermissionDenied(.accessibility)
        }
    }

    private func refreshFront() {
        let now = environment.frontmost()
        lock.lock()
        front = now
        lock.unlock()
    }

    private func terminated(_ application: RunningApplication) {
        refreshFront()
        lock.lock()
        let observers = terminationObservers
        lock.unlock()
        let identity = Self.identity(of: application)
        observers.forEach { $0(identity) }
    }

    private func running(_ app: RunningAppIdentity) -> RunningApplication? {
        guard let running = environment.application(app.processIdentifier), !running.isTerminated,
              Self.identity(of: running).isSameApp(as: app) else { return nil }
        return running
    }

    private static func facts(_ running: RunningApplication) -> RunningAppFacts? {
        guard !running.isTerminated else { return nil }
        return RunningAppFacts(identity: identity(of: running), isRegular: running.activationPolicy == .regular)
    }

    static func identity(of running: RunningApplication) -> RunningAppIdentity {
        RunningAppIdentity(processIdentifier: running.processIdentifier, bundleIdentifier: running.bundleIdentifier,
                           launchDate: running.launchDate ?? running.processStartDate,
                           name: running.localizedName ?? running.bundleIdentifier ?? localized("the App in front"))
    }
}

extension DesktopRunningApps {
    /// Each message and the whole reading are bounded, because a slow or hung
    /// App would otherwise hold up `apps.frontmost` and every Close and Quit.
    /// An App that is not active often reports its ⌘W item disabled, having no
    /// key window.
    enum AccessibilityMenus {
        static let messagingTimeout: Float = 0.25
        static let readingBound: TimeInterval = 1
        private static let accessibility = HostAccessibility()

        static func items(of processIdentifier: pid_t) -> [MenuItem]? {
            let deadline = Date().addingTimeInterval(readingBound)
            let app = AXUIElementCreateApplication(processIdentifier)
            guard case .value(let bar) = element(of: app, kAXMenuBarAttribute),
                  case .value(let menus) = elements(of: bar, kAXChildrenAttribute) else { return nil }
            var items: [MenuItem] = []
            for barItem in menus {
                guard Date() < deadline else { return items }
                let menu: AXUIElement
                switch elements(of: barItem, kAXChildrenAttribute) {
                case .value(let children): guard let first = children.first else { continue }; menu = first
                case .missing: continue
                case .unanswered: return items
                }
                let entries: [AXUIElement]
                switch elements(of: menu, kAXChildrenAttribute) {
                case .value(let children): entries = children
                case .missing: continue
                case .unanswered: return items
                }
                for entry in entries {
                    guard Date() < deadline else { return items }
                    guard let item = item(entry) else { return items }
                    items.append(item)
                }
            }
            return items
        }

        private enum Reading<Value> {
            case value(Value)
            case missing
            case unanswered
        }

        private static func copy(_ element: AXUIElement, _ attribute: String) -> Reading<CFTypeRef> {
            _ = accessibility.timeout(element, messagingTimeout)
            let (status, value) = accessibility.copy(element, attribute as CFString)
            switch status {
            case .success: return value.map { .value($0) } ?? .missing
            case .noValue, .attributeUnsupported, .invalidUIElement: return .missing
            default: return .unanswered
            }
        }

        private static func element(of element: AXUIElement, _ attribute: String) -> Reading<AXUIElement> {
            switch copy(element, attribute) {
            case .value(let value) where CFGetTypeID(value) == AXUIElementGetTypeID():
                return .value(unsafeBitCast(value, to: AXUIElement.self))
            case .unanswered: return .unanswered
            default: return .missing
            }
        }

        private static func elements(of element: AXUIElement, _ attribute: String) -> Reading<[AXUIElement]> {
            switch copy(element, attribute) {
            case .value(let value):
                guard let array = value as? [AnyObject] else { return .missing }
                return .value(array.compactMap { CFGetTypeID($0) == AXUIElementGetTypeID()
                    ? unsafeBitCast($0, to: AXUIElement.self) : nil })
            case .missing: return .missing
            case .unanswered: return .unanswered
            }
        }

        private static func item(_ entry: AXUIElement) -> MenuItem? {
            _ = accessibility.timeout(entry, messagingTimeout)
            let attributes = [kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXEnabledAttribute]
            let (status, values) = accessibility.multiple(entry, attributes as CFArray)
            switch status {
            case .success: break
            case .noValue, .attributeUnsupported, .invalidUIElement:
                return MenuItem(commandCharacter: nil, commandModifiers: nil, isEnabled: false, press: { .failed })
            default: return nil
            }
            // An attribute the item lacks comes back as an AXValue holding
            // its error.
            let read = (values as? [AnyObject]) ?? []
            func value(_ index: Int) -> AnyObject? {
                guard index < read.count, CFGetTypeID(read[index]) != AXValueGetTypeID() else { return nil }
                return read[index]
            }
            return MenuItem(commandCharacter: value(0) as? String, commandModifiers: (value(1) as? NSNumber)?.intValue,
                            isEnabled: (value(2) as? NSNumber)?.boolValue ?? false) {
                _ = accessibility.timeout(entry, messagingTimeout)
                switch accessibility.action(entry, kAXPressAction as CFString) {
                case .success: return .pressed
                case .cannotComplete: return .noReply
                default: return .failed
                }
            }
        }
    }
}

extension DesktopRunningApps.Environment {
    static var live: DesktopRunningApps.Environment {
        DesktopRunningApps.Environment(
            frontmost: { NSWorkspace.shared.frontmostApplication },
            application: { NSRunningApplication(processIdentifier: $0) },
            ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
            observe: { activated, terminated in
                let center = NSWorkspace.shared.notificationCenter
                let tokens = [
                    center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                       queue: .main) { _ in activated() },
                    center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil,
                                       queue: .main) { notification in
                        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                            as? NSRunningApplication else { return }
                        terminated(application)
                    }
                ]
                return ObservationTokens(center: center, tokens: tokens)
            },
            isAccessibilityTrusted: { AXIsProcessTrusted() },
            menuItems: DesktopRunningApps.AccessibilityMenus.items(of:)
        )
    }
}

final class HostConfirmationPanel: HostConfirming {
    private var shown: [UUID: ConfirmationNSPanel] = [:]
    private let keyWindow: () -> NSWindow?
    private let requester: (PluginID) -> HostConfirmationRequester?
    private let ownWindow: (PluginID) -> HostConfirmingPanel?

    init(keyWindow: @escaping () -> NSWindow? = { NSApp.keyWindow },
         requester: @escaping (PluginID) -> HostConfirmationRequester? = { _ in nil },
         ownWindow: @escaping (PluginID) -> HostConfirmingPanel? = { _ in nil }) {
        self.keyWindow = keyWindow
        self.requester = requester
        self.ownWindow = ownWindow
    }

    func confirm(_ confirmation: HostConfirmation, for action: ActionConfiguration,
                 answer: @escaping (HostConfirmationAnswer) -> Void) -> () -> Void {
        let origin = keyWindow().flatMap { $0.isVisible ? $0 : nil }
        let requester = requester(action.pluginID)
        if let host = ownWindow(action.pluginID) ?? origin as? HostConfirmingPanel {
            return host.presentConfirmation(confirmation, requester: requester, answer: answer)
        }
        let preferredWidth = HostStyle.confirmationWidth(for: confirmation)
        let panel = ConfirmationNSPanel(contentRect: NSRect(x: 0, y: 0, width: preferredWidth, height: 140),
                                        styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
        let token = UUID()
        let respond: (HostConfirmationAnswer) -> Void = { [weak self] response in
            guard self?.close(token) == true else { return }
            answer(response)
        }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.usableFrame.size ?? NSSize(width: 800, height: 600)
        let width = min(preferredWidth, max(240, visible.width - 32))
        let height = min(640, max(240, visible.height - 32))
        let sheet = HostConfirmationSheetView(confirmation: confirmation, requester: requester,
                                             width: width, maximumHeight: height, embedded: false, respond: respond)
        let controller = NSViewController()
        controller.view = HostConfirmationPanelContentView(sheet: sheet)
        panel.contentViewController = controller
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior.insert(.transient)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.setAccessibilityLabel(confirmation.localizedTitle)
        panel.onCancel = { respond(.declined) }
        shown[token] = panel
        place(panel, over: origin)
        panel.returnsKeyTo = origin
        panel.makeKeyAndOrderFront(nil)
        return { [weak self] in _ = self?.close(token) }
    }

    private func close(_ token: UUID) -> Bool {
        guard let panel = shown.removeValue(forKey: token) else { return false }
        let previous = panel.returnsKeyTo
        panel.orderOut(nil)
        if panel.isKeyWindow || NSApp.keyWindow == nil, let previous, previous.isVisible {
            previous.makeKeyAndOrderFront(nil)
        }
        return true
    }

    private func place(_ panel: NSPanel, over window: NSWindow?) {
        let size = panel.contentViewController?.view.fittingSize ?? panel.frame.size
        let pointer = NSEvent.mouseLocation
        let screen = window?.screen ?? NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        var origin = if let frame = window?.frame {
            NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - 40 - size.height)
        } else {
            NSPoint(x: pointer.x - size.width / 2, y: pointer.y - size.height - 12)
        }
        if let visible = screen?.usableFrame {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}

final class ConfirmationNSPanel: HostPanel {
    var onCancel: (() -> Void)?
    weak var returnsKeyTo: NSWindow?

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handlesConfirmationKey(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handlesConfirmationKey(event) { return }
        super.sendEvent(event)
    }

    private func handlesConfirmationKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
        switch event.charactersIgnoringModifiers {
        case "\u{1B}":
            if !event.isARepeat { cancelOperation(nil) }
            return true
        case "\r", "\u{03}": // Return, keypad Enter: the filled button, if Return may press it
            if !event.isARepeat { contentView?.hostDefaultButton?.performClick(nil) }
            return true
        default:
            return false
        }
    }
}

struct HostConfirmationRequester: Equatable {
    let name: String
    let icon: MenuItemIcon
}
