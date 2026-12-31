import AppKit

struct SettingsStageInfo: Equatable {
    var size: CGSize = .zero
    var soft = false
}

@MainActor extension HostEnvironment {
    var settingsStage: SettingsStageInfo {
        get { self[SettingsStageKey.self]() }
        set { self[SettingsStageKey.self] = { newValue } }
    }

    // Glass observes the stage's bounds directly. Reading them on demand
    // keeps a resize from invalidating every text and model reader.
    mutating func trackSettingsStage(_ stage: NSView, soft: Bool) {
        settingsStageSpace = stage
        self[SettingsStageKey.self] = { [weak stage] in
            SettingsStageInfo(size: stage?.bounds.size ?? .zero, soft: soft)
        }
    }

    /// The view whose bounds' top-left corner is the stage's top-left
    /// corner; nil outside Settings. It need not be an ancestor of
    /// the glass: the Open Menu panel floats over the window beside it.
    var settingsStageSpace: NSView? {
        get { self[SettingsStageSpaceKey.self]?.view }
        set { self[SettingsStageSpaceKey.self] = WeakStageSpace(newValue) }
    }
}

private enum SettingsStageKey: HostEnvironmentKey {
    static let defaultValue: @MainActor () -> SettingsStageInfo = { SettingsStageInfo() }
}

private enum SettingsStageSpaceKey: HostEnvironmentKey {
    static let defaultValue: WeakStageSpace? = nil
}

private final class WeakStageSpace {
    weak var view: NSView?

    init(_ view: NSView?) {
        self.view = view
    }
}
