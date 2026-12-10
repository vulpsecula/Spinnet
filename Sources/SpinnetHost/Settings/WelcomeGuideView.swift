import AppKit
import Combine
import SpinnetCore

extension WelcomeGuideStep {
    var title: String {
        switch self {
        case .welcome: return localized("Welcome to Spinnet")
        case .systemPermissions: return localized("System Permissions")
        case .menuTrigger: return localized("Open the Menu")
        case .officialPlugins: return localized("Install Plugins")
        case .finish: return localized("You're Ready")
        }
    }

    /// The finish step's Starter Menu choice, naming what it places.
    static func starterMenuSummary(_ names: [String]) -> String {
        let list = names.formatted(.list(type: .and).locale(HostLocalization.locale))
        return localized("\(list) fill your empty Slots, ready to use. Rearrange or replace them at any time.")
    }

    static var emptyMenuSummary: String {
        localized("Every Slot starts empty, and you add Menu Items from the Library yourself.")
    }

    /// Why Open Menu Editor is unavailable while installs are under way.
    static var installsUnderWayNote: String {
        localized("Open Menu Editor is available once the Official Plugins being installed are done.")
    }
}

extension SettingsWindowModel {
    /// What the open Welcome Guide sheet presents, for the Settings seam.
    var welcomeGuideAccessibleNames: [String] {
        let guide = welcomeGuide
        var names = [localized("Welcome Guide"), guide.step.title]
        switch guide.step {
        case .welcome:
            break
        case .systemPermissions:
            for permission in PluginSystemPermission.allCases {
                names.append("\(permission.localizedTitle): \(privacy.statusTitle(for: permission))")
                names.append(privacy.actionTitle(for: permission).replacingOccurrences(of: "…", with: ""))
            }
        case .menuTrigger:
            names.append(contentsOf: [localized("Menu Trigger"), localized("Mouse trigger"), localized("Click & Drag"), localized("Keyboard shortcut optional")])
        case .officialPlugins:
            names.append(contentsOf: officialPlugins.accessibleNames)
        case .finish:
            if offersStarterMenu {
                names.append(contentsOf: [localized("Starter Menu"), localized("Empty Menu")])
            }
            names.append(localized("Open Menu Editor"))
            if !guide.canComplete { names.append(WelcomeGuideStep.installsUnderWayNote) }
        }
        if guide.canGoBack { names.append(localized("Back")) }
        if guide.step != .finish {
            names.append(guide.step == .officialPlugins ? officialPlugins.continueTitle : localized("Continue"))
            names.append(localized("Skip Welcome Guide"))
        }
        return names
    }
}
