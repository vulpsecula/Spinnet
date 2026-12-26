import Foundation
import SpinnetCore

extension PluginCapability {
    var localizedTitle: String { localized(key: title) }
    var localizedExplanation: String { localized(key: explanation) }
}

extension PluginSystemPermission {
    var localizedTitle: String { localized(key: title) }
}

extension MenuItemPresetReadiness {
    var localizedLabel: String { localized(key: label) }
}

extension CommandConfigurationFieldKind {
    var localizedTitle: String { localized(key: title) }
}

extension ScreenshotSettings.AfterCapture {
    var localizedTitle: String { localized(key: title) }
}

extension ScreenshotSettings.FileFormat {
    var localizedTitle: String { localized(key: title) }
}

extension MenuItemPreset {
    var localizedStateLabel: String {
        guard unavailableReason == nil else { return localized("Unavailable") }
        return needsPluginSettings ? localized("Needs Plugin Settings") : readiness.localizedLabel
    }

    var localizedUnavailableReason: String? {
        unavailableReason == .capabilityDenied ? localized("Its Actions are unavailable until you allow its access")
            : unavailableReason?.localizedDescription
    }

    var localizedConfigurationLabel: String {
        isConfigurable ? localized("Configurable") : localized("No Configuration")
    }

    var localizedAccessibilityLabel: String {
        let commandNames = commands.map(\.title).joined(separator: localized(", "))
        let state = [name, localizedStateLabel, localizedConfigurationLabel]
            + (localizedUnavailableReason.map { [$0] } ?? [])
        return localized("\(state.joined(separator: localized(", "))), Commands: \(commandNames)")
    }
}

func localizedRefusal(_ reason: String) -> String {
    reason == AppScriptDeclaration.retiredScopeReason
        ? localized("This version no longer works with Spinnet. Update it, or install its current version from the Marketplace.") : reason
}

extension ActionUnavailableReason {
    var localizedDescription: String {
        switch self {
        case .pluginMissing: return localized("Plugin is not registered")
        case .pluginDisabled: return localized("Plugin is disabled")
        case .pluginRefused(let reason): return localizedRefusal(reason)
        case .commandMissing: return localized("Command is no longer registered")
        case .commandChanged: return localized("Command definition changed")
        case .resourceMissing: return localized("Referenced resource is missing")
        case .externalAppMissing(let app): return localized("Install \(app) to use \(app) Commands")
        case .externalAppConnectionRequired(let app): return localized("Connect \(app) in Plugin Settings")
        case .externalAppNotRunning(let app): return localized("Start \(app) to use its Commands")
        case .externalAppOperationUnsupported:
            return localized("This External App operation is not supported by Spinnet")
        case .capabilityDenied: return localized("Allow this Plugin's access in the Library")
        case .systemPermissionDenied: return localized("Enable Accessibility in Privacy & Permissions")
        case .hostServiceUnavailable: return localized("Required Host Service is not available in this version")
        case .screenRecordingDenied: return localized("Enable Screen Recording in Privacy & Permissions")
        case .pluginSettingsIncomplete: return localized("Complete this Plugin's Plugin Settings in the Library")
        case .saveFolderUnavailable:
            return localized("Screenshot save folder is missing or not writable; choose it again in Screenshot Plugin Settings")
        }
    }
}

extension DeepLinkTemplate.Parameter {
    var localizedDisclosure: String {
        switch kind {
        case .choice: return disclosure
        case .text: return localized("\(key): text, at most \(maxLength ?? 0) characters")
        }
    }
}

extension PluginViewRepairRoute {
    var localizedGuidance: String {
        switch self {
        case .pluginSettings: return localized("See this Plugin's settings and what it can access")
        case .privacyAndPermissions: return ActionUnavailableReason.systemPermissionDenied.localizedDescription
        }
    }

    var localizedTitle: String {
        switch self {
        case .pluginSettings: return localized("Open Plugin Settings")
        case .privacyAndPermissions: return localized("Open Privacy & Permissions")
        }
    }
}

func localizedFailure(_ error: Error) -> String {
    switch error {
    case let failure as PluginUpdateError: return localized(failure.text(resetTime: localizedResetTime))
    case let failure as PluginRepositoryError: return localized(failure.text(resetTime: localizedResetTime))
    default: return error.localizedDescription
    }
}

private func localizedResetTime(_ reset: Date) -> String {
    reset.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(HostLocalization.locale))
}

extension PluginUpdateRefusal {
    var localizedReason: String { localized(reasonText) }
}

extension HostConfirmation {
    var localizedTitle: String { localized(titleText) }
    var localizedMessage: String { localized(sentences: messageText) }
    var localizedConfirmTitle: String { localized(confirmTitleText) }
}

extension HostConfirmationDetails {
    var localizedTitle: String { localized(titleText) }
    var localizedSummary: String { localized(sentences: summaryText) }
}

extension HostConfirmationDetails.Row {
    var localizedTitle: String { localized(titleText) }
    var localizedDetail: String { detailText.map { localized($0) }.joined(separator: "\n") }
}

extension HostActivity {
    var localizedName: String { localized(nameText) }
    var localizedStatus: String { localized(statusText) }
}

extension ReviewedServicesSurface {
    var localizedProblem: String? { problem.map { localized(key: $0) } }

    var localizedPlaceholder: String {
        hasNoServices ? localized("No Homebrew services for this account") : localized("Reading Homebrew Services…")
    }
}

extension ReviewedServicesSurface.Row {
    var localizedStatus: String {
        guard userOwned else { return localized("Run by the system") }
        switch status {
        case "started": return localized("Running") // Not localized: Homebrew's status
        case "none", "stopped": return localized("Stopped") // Not localized: Homebrew's status
        case "scheduled": return localized("Scheduled") // Not localized: Homebrew's status
        case "error": return localized("Stopped with an error") // Not localized: Homebrew's status
        default: return status
        }
    }

    var isLoaded: Bool { status != "none" && status != "stopped" } // Not localized: Homebrew's status
}
