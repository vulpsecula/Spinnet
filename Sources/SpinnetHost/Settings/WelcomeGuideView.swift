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
        case .moreActions: return localized("More Actions")
        }
    }

    static func failedInstallsNote(_ names: [String]) -> String {
        let list = names.formatted(.list(type: .and).locale(HostLocalization.locale))
        return localized("Couldn’t install \(list). Go back to try again.")
    }
}

extension MenuTriggerModel {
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

    func openingInstruction(accessibilityGranted: Bool) -> String {
        guard isEnabled else { return localized("Spinnet is off") }
        let lines = openingInstructions(accessibilityGranted: accessibilityGranted)
        return lines.isEmpty ? localized("Allow Accessibility, or record a keyboard shortcut") : lines.joined(separator: "\n")
    }

    func runsOnRelease(accessibilityGranted: Bool) -> Bool {
        accessibilityGranted && (mouseClickDragEnabled || trackpadTrigger != .off && trackpadClickDragEnabled)
    }
}

extension WelcomeGuidePracticeModel.Part {
    func title(isFirst: Bool) -> String {
        let plugin: PluginID
        switch self {
        case .selectText: return localized("Select the text on the left")
        case .openMenu: return localized("Open the Menu")
        case .runAnything: return localized("Choose any Menu Item")
        case .copy: plugin = OfficialPlugin.copySelectedText
        case .paste: plugin = OfficialPlugin.paste
        case .openLink: plugin = OfficialPlugin.smartJump
        }
        let name = OfficialPlugin.title(of: plugin)
        return isFirst ? localized("Choose \(name)") : localized("Open the Menu again and choose \(name)")
    }
}

extension OfficialPlugin {
    static func title(of id: PluginID) -> String { all.first { $0.id == id }?.title ?? id.rawValue }
}
