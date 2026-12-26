import AppKit

struct SettingsStageInfo: Equatable {
    var size: CGSize = .zero
    var soft = false
}

extension HostEnvironment {
    var settingsStage: SettingsStageInfo {
        get { self[SettingsStageKey.self] }
        set { self[SettingsStageKey.self] = newValue }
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
    static let defaultValue = SettingsStageInfo()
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
