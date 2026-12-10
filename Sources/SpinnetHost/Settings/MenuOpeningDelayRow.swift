import Foundation

/// General's Menu opening delay. Zero opens the Menu on the trigger press;
/// above zero a shorter press goes to the Current App as if Spinnet had not
/// seen it.
enum MenuOpeningDelayRow {
    static var title: String { localized("Menu Opening Delay") }
    static let step: TimeInterval = 0.05
    static func valueText(for delay: TimeInterval) -> String {
        delay <= 0 ? localized("Opens at once") : localized("\(Int((delay * 1000).rounded())) ms")
    }

    static func accessibleName(for delay: TimeInterval) -> String {
        "\(title): \(valueText(for: delay))"
    }

    /// With a delay the keyboard shortcut is read from the event tap, which
    /// needs Accessibility; without it the shortcut stays a hot key that
    /// opens at once.
    static func shortcutNote(trigger: MenuTriggerModel, accessibilityGranted: Bool) -> String? {
        guard trigger.keyboardOpeningDelay > 0, trigger.keyboardShortcut != nil, !accessibilityGranted else { return nil }
        return localized("Without Accessibility, the keyboard shortcut still opens the Menu at once.")
    }
}

/// General's trackpad opening delay, shown while a trackpad trigger is
/// chosen. It is separate from the Menu opening delay and never under
/// 250 ms, so the system's gestures with the same fingers begin first.
enum TrackpadOpeningDelayRow {
    static var title: String { localized("Trackpad Opening Delay") }
    static func accessibleName(for delay: TimeInterval) -> String {
        "\(title): \(MenuOpeningDelayRow.valueText(for: delay))"
    }
}
