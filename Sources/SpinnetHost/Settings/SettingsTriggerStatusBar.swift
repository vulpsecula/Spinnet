/// The foot of the Settings sidebar (#143): how the Menu opens, at a glance.
/// A green dot when every set trigger works, an orange one and a warning
/// when Accessibility is missing or another mouse utility may take the same
/// button, and "Spinnet is off" with Turn On while the master switch is off.
/// The lit icons are the triggers that are set, in the Open Menu panel's
/// order: mouse, keyboard, trackpad. A click opens that panel.
enum SettingsTriggerStatusBar {
    enum State: Equatable { case ready, needsAttention, off }

    static func state(enabled: Bool, accessibilityGranted: Bool, hasMouseConflict: Bool,
                      usesAccessibility: Bool) -> State {
        guard enabled else { return .off }
        if (usesAccessibility && !accessibilityGranted) || hasMouseConflict { return .needsAttention }
        return .ready
    }

    /// What VoiceOver reads: each set trigger, or what needs attention.
    static func accessibilityLabel(state: State, mouse: String, shortcut: String?, fingers: Int?) -> String {
        switch state {
        case .off:
            return localized("Spinnet is off. Turn it on")
        case .needsAttention:
            return localized("Open Menu: Accessibility is needed for the mouse and trackpad triggers")
        case .ready:
            var parts = [mouse]
            if let shortcut { parts.append(shortcut) }
            if let fingers { parts.append(localized("\(fingers) fingers on the trackpad")) }
            return localized("Open Menu: \(parts.joined(separator: ", "))")
        }
    }
}
