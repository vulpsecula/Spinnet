import Foundation

/// The Apps no Plugin may control, link into or press keys in, and that open
/// no file for one, because they run whatever they are told to: through one of
/// them a Plugin could do anything, whatever it declares. The same list is in
/// PluginAPI/reference/app-scripts.md and the manifest schema.
public enum RefusedApps {
    public static let bundleIDs = [
        "com.apple.systemevents",
        "com.apple.VoiceOver",
        "com.apple.Terminal",
        "com.apple.ScriptEditor2",
        "com.apple.Automator",
        "com.apple.shortcuts",
        "com.apple.shortcuts.events",
        "com.apple.FolderActionsSetup",
        "com.apple.FolderActionsDispatcher",
        "com.apple.RemoteDesktop",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "com.latenightsw.ScriptDebugger8",
        "com.red-sweater.fastscripts3",
        "com.stairways.keyboardmaestro.engine",
        "com.stairways.keyboardmaestro.editor",
        "com.stairways.keyboardmaestro.editor.engine",
        "org.hammerspoon.Hammerspoon",
        "com.hegenberg.BetterTouchTool",
        "com.hegenberg.bettertouchtool-setapp",
        "com.runningwithcrayons.Alfred",
        "at.obdev.LaunchBar",
        "com.vulpsecula.SpinnetHost",
        "com.vulpsecula.SpinnetHost.dev"
    ]

    private static let lowercased = Set(bundleIDs.map { $0.lowercased() })

    /// macOS takes bundle IDs without regard to case. The Spinnet that is
    /// running is refused under whatever ID it has.
    public static func contains(_ bundleID: String) -> Bool {
        let bundleID = bundleID.lowercased()
        return lowercased.contains(bundleID) || bundleID == Bundle.main.bundleIdentifier?.lowercased()
    }
}
