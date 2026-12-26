import AppKit
import SpinnetCore

enum HostResourceAvailability {
    static func missingReason(for action: ActionConfiguration) -> ActionUnavailableReason? {
        missingReason(for: action, screenshotSettings: ScreenshotSettings(defaults: .standard))
    }

    static func missingReason(
        for action: ActionConfiguration,
        screenshotSettings: ScreenshotSettings
    ) -> ActionUnavailableReason? {
        ActionResourceAvailability.missingReason(
            for: action,
            applicationExists: applicationExists
        ) ?? screenshotSettings.unavailableReason(for: action)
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
