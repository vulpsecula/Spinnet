#if DEBUG
import AppKit

/// The Developer section, last on the General page of a DEBUG Host.
enum DeveloperSettingsSection {
    /// The section's names, in the order its controls appear.
    static var accessibleNames: [String] { [
        localized("Developer"),
        localized("Relaunch Spinnet"),
        localized("Lifecycle Test Window"),
        localized("Reinstall Background Component"),
        localized("Remove Background Component"),
        localized("Record Task logs"),
        localized("Copy Diagnostics"),
        localized("Reveal Data Folder"),
        localized("Copy Log Stream Command")
    ] }
}
#endif
