import AppKit

/// Where the Settings stage is, for glass that draws the stage behind it:
/// its size, and whether it is a content page's softer stage.
struct SettingsStageInfo: Equatable {
    var size: CGSize = .zero
    var soft = false
}

extension HostEnvironment {
    /// The Settings stage's size and whether it is a content page's softer
    /// stage (SwiftUI's \.settingsStage).
    var settingsStage: SettingsStageInfo {
        get { self[SettingsStageKey.self] }
        set { self[SettingsStageKey.self] = newValue }
    }

    /// The view whose bounds' top-left corner is the stage's top-left
    /// corner (SwiftUI's named space "settings-stage", or a space and a
    /// stageOrigin); nil outside Settings. It need not be an ancestor of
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
