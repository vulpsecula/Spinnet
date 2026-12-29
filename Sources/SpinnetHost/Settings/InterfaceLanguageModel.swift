import Foundation

final class InterfaceLanguageModel: ObservableObject {
    @Published var choice: InterfaceLanguage {
        didSet {
            guard choice != oldValue else { return }
            save(choice)
        }
    }

    /// Only a Host running from an app bundle can reopen itself; otherwise
    /// the page asks the user to quit and open Spinnet again.
    let canRelaunch: Bool
    private let launchChoice: InterfaceLanguage
    private let defaults: UserDefaults
    private let relaunchHost: () -> Void

    static let choiceKey = "general.interface-language"
    static let appleLanguagesKey = "AppleLanguages" // Not localized: a defaults key

    init(defaults: UserDefaults, canRelaunch: Bool = HostRelaunch.isAvailable,
         relaunch: @escaping () -> Void = HostRelaunch.relaunch) {
        self.defaults = defaults
        self.canRelaunch = canRelaunch
        relaunchHost = relaunch
        let saved = defaults.string(forKey: Self.choiceKey).flatMap(InterfaceLanguage.init(rawValue:)) ?? .system
        launchChoice = saved
        choice = saved
    }

    var needsRelaunch: Bool { choice != launchChoice }
    var offersRelaunch: Bool { needsRelaunch && canRelaunch }

    func relaunch() {
        guard offersRelaunch else { return }
        relaunchHost()
    }

    private func save(_ choice: InterfaceLanguage) {
        if choice == .system {
            defaults.removeObject(forKey: Self.choiceKey)
        } else {
            defaults.set(choice.rawValue, forKey: Self.choiceKey)
        }
        Self.tellMacOS(choice, in: defaults)
    }

    /// macOS reads it as a process starts, before any of Spinnet's code runs.
    static func tellMacOS(_ choice: InterfaceLanguage, in defaults: UserDefaults) {
        if choice == .system { defaults.removeObject(forKey: appleLanguagesKey) }
        else { defaults.set([choice.rawValue], forKey: appleLanguagesKey) }
    }
}
