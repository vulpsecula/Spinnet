/// The trigger readiness and spoken summary for the sidebar foot card.
enum SettingsTriggerStatusBar {
    enum State: Equatable { case ready, needsAttention, off }

    static func state(enabled: Bool, accessibilityGranted: Bool, hasMouseConflict: Bool,
                      usesAccessibility: Bool) -> State {
        guard enabled else { return .off }
        if (usesAccessibility && !accessibilityGranted) || hasMouseConflict { return .needsAttention }
        return .ready
    }

    static func detail(state: State, accessibilityGranted: Bool) -> String {
        switch state {
        case .ready: return ""
        case .off: return localized("Spinnet is off")
        case .needsAttention:
            return accessibilityGranted ? localized("Mouse button conflict") : localized("Accessibility required")
        }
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
