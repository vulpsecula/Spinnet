import AppKit
import SpinnetCore

enum HostResourceAvailability {
    static func missingReason(for action: ActionConfiguration) -> ActionUnavailableReason? {
        missingReason(for: action, screenshotSettings: ScreenshotSettings(defaults: .standard))
    }

    static func missingReason(
        for action: ActionConfiguration,
        screenshotSettings: @autoclosure () -> ScreenshotSettings
    ) -> ActionUnavailableReason? {
        if ScreenshotSettings.applies(to: action) { return screenshotSettings().unavailableReason }
        return ActionResourceAvailability.missingReason(
            for: action,
            applicationExists: applicationExists
        )
    }

    static func resourceExists(
        kind: CommandConfigurationFieldKind,
        value: String
    ) -> Bool {
        ActionResourceAvailability.resourceExists(
            kind: kind,
            value: value,
            applicationExists: applicationExists
        )
    }

    private static func applicationExists(_ bundleIdentifier: String) -> Bool {
        NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: bundleIdentifier
        ) != nil
    }
}
