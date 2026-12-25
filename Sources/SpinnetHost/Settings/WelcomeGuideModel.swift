import AppKit
import Combine

/// The Welcome Guide's steps, in order.
enum WelcomeGuideStep: String, CaseIterable, Equatable {
    case welcome
    case systemPermissions
    case menuTrigger
    case officialPlugins
    /// The user installs a Plugin from the Marketplace and drags it into a
    /// Slot.
    case addPlugin
    /// The user opens the Menu and runs Actions on it.
    case tryIt
    /// The stage plays Plugins that work in every App.
    case everyApp
    /// The stage plays Plugins that belong to one App.
    case oneApp

    var isLast: Bool { self == Self.allCases.last }
}

/// How the default Menu starts when it is empty.
enum WelcomeGuideMenuStart: Equatable {
    /// The Starter Menu's Menu Items fill the empty Slots.
    case starterMenu
    /// Every Slot stays empty.
    case empty
}

/// Owns whether the Welcome Guide shows and which step it is on.
///
/// The guide opens by itself only at a launch with no Plugin installed, and
/// only until the user has completed or skipped it once. General reopens it
/// at any time.
final class WelcomeGuideModel: ObservableObject {
    @Published private(set) var isPresented = false
    @Published private(set) var step: WelcomeGuideStep = .welcome {
        didSet {
            guard step != oldValue else { return }
            practice.reset()
            onLeave?(oldValue)
        }
    }
    let practice: WelcomeGuidePracticeModel
    /// The Official Plugins step's choice, when it offers the Starter Menu.
    @Published var menuStart: WelcomeGuideMenuStart = .starterMenu

    /// Finishing the guide continues in the Menu Editor.
    var onComplete: (() -> Void)?
    /// The Add a Plugin or Try It step begins: both work on the user's own
    /// Menu, so what the guide places has to be on it.
    var onMenuNeeded: (() -> Void)?
    /// The step that was left; the guide is already on the next one.
    var onLeave: ((WelcomeGuideStep) -> Void)?
    /// Each opening starts the Official Plugins step afresh.
    var onOpen: (() -> Void)?
    /// Completed or skipped: what it had under way ends.
    var onClose: (() -> Void)?

    private let defaults: UserDefaults
    private let hasInstalledPlugins: () -> Bool

    init(defaults: UserDefaults, hasInstalledPlugins: @escaping () -> Bool,
         clipboardChangeCount: @escaping () -> Int = { NSPasteboard.general.changeCount }) {
        self.defaults = defaults
        practice = WelcomeGuidePracticeModel(clipboardChangeCount: clipboardChangeCount)
        self.hasInstalledPlugins = hasInstalledPlugins
    }

    func openAtLaunchIfNeeded() {
        let resumed = defaults.string(forKey: Self.resumeStepKey).flatMap(WelcomeGuideStep.init(rawValue:))
        defaults.removeObject(forKey: Self.resumeStepKey)
        // Spinnet reopened itself mid-guide, often to apply Screen
        // Recording: continue where the user was, even in a guide reopened
        // from General and whatever they installed.
        if let resumed {
            open()
            move(to: resumed)
            return
        }
        guard !defaults.bool(forKey: Self.finishedKey), !hasInstalledPlugins() else { return }
        open()
    }

    /// Completed or skipped, either of which keeps it from opening at launch.
    static let finishedKey = "welcome-guide.finished"
    /// The step an open guide was on when Spinnet reopened itself.
    static let resumeStepKey = "welcome-guide.resume-step"

    /// Spinnet is reopening itself: an open guide reopens at this step.
    func rememberStepForNextLaunch() {
        guard isPresented else { return }
        defaults.set(step.rawValue, forKey: Self.resumeStepKey)
    }

    /// The quit was cancelled, and the guide is still open.
    func forgetStepForNextLaunch() {
        defaults.removeObject(forKey: Self.resumeStepKey)
    }

    /// Closes the guide for good; General can still reopen it.
    func skip() {
        defaults.set(true, forKey: Self.finishedKey)
        isPresented = false
        onClose?()
    }

    func open() {
        onOpen?()
        step = .welcome
        menuStart = .starterMenu
        isPresented = true
    }

    func complete() {
        skip()
        onComplete?()
    }

    var canGoBack: Bool { step != .welcome }

    func next() {
        let steps = WelcomeGuideStep.allCases
        guard let index = steps.firstIndex(of: step), index + 1 < steps.count else { return }
        move(to: steps[index + 1])
    }

    private func move(to next: WelcomeGuideStep) {
        step = next
        if next == .addPlugin || next == .tryIt { onMenuNeeded?() }
    }

    func back() {
        let steps = WelcomeGuideStep.allCases
        guard let index = steps.firstIndex(of: step), index > 0 else { return }
        step = steps[index - 1]
    }
}
