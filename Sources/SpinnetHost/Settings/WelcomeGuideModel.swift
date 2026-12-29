import AppKit
import Combine

enum WelcomeGuideStep: String, CaseIterable, Equatable {
    case welcome
    case systemPermissions
    case menuTrigger
    case officialPlugins
    case addPlugin
    case tryIt
    case moreActions

    var isLast: Bool { self == Self.allCases.last }
}

enum WelcomeGuideMenuStart: Equatable {
    case starterMenu
    case empty
}

final class WelcomeGuideModel: ObservableObject {
    @Published private(set) var isPresented = false
    @Published private(set) var step: WelcomeGuideStep = .welcome {
        didSet {
            guard step != oldValue else { return }
            practice.reset()
            cameBack = false
            onLeave?(oldValue)
        }
    }
    private(set) var cameBack = false
    let practice: WelcomeGuidePracticeModel
    @Published var menuStart: WelcomeGuideMenuStart = .starterMenu

    var onComplete: (() -> Void)?
    var onMenuNeeded: (() -> Void)?
    var onLeave: ((WelcomeGuideStep) -> Void)?
    var onOpen: (() -> Void)?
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

    static let finishedKey = "welcome-guide.finished"
    static let resumeStepKey = "welcome-guide.resume-step"

    func rememberStepForNextLaunch() {
        guard isPresented else { return }
        defaults.set(step.rawValue, forKey: Self.resumeStepKey)
    }

    func forgetStepForNextLaunch() {
        defaults.removeObject(forKey: Self.resumeStepKey)
    }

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
        cameBack = true
    }
}
