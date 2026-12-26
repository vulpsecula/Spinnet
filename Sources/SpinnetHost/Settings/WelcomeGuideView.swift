import AppKit
import SpinnetCore

extension WelcomeGuideStep {
    var title: String {
        switch self {
        case .welcome: return localized("Welcome to Spinnet")
        case .systemPermissions: return localized("System Permissions")
        case .menuTrigger: return localized("Open the Menu")
        case .officialPlugins: return localized("Install Plugins")
        case .addPlugin: return localized("Add a Plugin")
        case .tryIt: return localized("Try It")
        case .everyApp: return localized("For Every App")
        case .oneApp: return localized("For One App")
        }
    }

    static func failedInstallsNote(_ names: [String]) -> String {
        let list = names.formatted(.list(type: .and).locale(HostLocalization.locale))
        return localized("Couldn’t install \(list). Go back to try again.")
    }
}

extension MenuTriggerModel {
    /// What the user does to open the Menu, one line for each trigger that
    /// works now: the mouse and trackpad need Accessibility.
    func openingInstructions(accessibilityGranted: Bool) -> [String] {
        guard isEnabled else { return [] }
        var lines: [String] = []
        if accessibilityGranted {
            let button = MouseTriggerButton.displayName(for: mouseButton)
            lines.append(mouseOpeningDelay > 0 ? localized("Hold \(button)") : localized("Press \(button)"))
        }
        if let shortcut = keyboardShortcut?.displayValue {
            lines.append(keyboardOpeningDelay > 0 ? localized("Hold \(shortcut)") : localized("Press \(shortcut)"))
        }
        if accessibilityGranted, let fingers = trackpadTrigger.fingerCount {
            lines.append(localized("Rest \(fingers) fingers on the trackpad"))
        }
        return lines
    }

    /// The same as one text, or why nothing opens the Menu.
    func openingInstruction(accessibilityGranted: Bool) -> String {
        guard isEnabled else { return localized("Spinnet is off") }
        let lines = openingInstructions(accessibilityGranted: accessibilityGranted)
        return lines.isEmpty ? localized("Allow Accessibility, or record a keyboard shortcut") : lines.joined(separator: "\n")
    }

    /// Whether letting go of the trigger runs the Menu Item under the pointer.
    func runsOnRelease(accessibilityGranted: Bool) -> Bool {
        accessibilityGranted && (mouseClickDragEnabled || trackpadTrigger != .off && trackpadClickDragEnabled)
    }
}

extension WelcomeGuidePracticeModel.Part {
    var title: String {
        switch self {
        case .openMenu: localized("Open the Menu")
        case .copy: localized("Choose \(OfficialPlugin.title(of: OfficialPlugin.copySelectedText))")
        case .paste: localized("Open the Menu again and choose \(OfficialPlugin.title(of: OfficialPlugin.paste))")
        case .openLink: localized("Open the Menu again and choose \(OfficialPlugin.title(of: OfficialPlugin.smartJump))")
        case .runAnything: localized("Choose any Menu Item")
        }
    }
}

extension OfficialPlugin {
    static func title(of id: PluginID) -> String { all.first { $0.id == id }?.title ?? id.rawValue }
}
