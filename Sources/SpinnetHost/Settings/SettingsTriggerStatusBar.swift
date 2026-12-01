import SwiftUI

/// The foot of the Settings sidebar (#143): how the Menu opens, at a glance.
/// A green dot when every set trigger works, an orange one and a warning
/// when Accessibility is missing or another mouse utility may take the same
/// button, and "Spinnet is off" with Turn On while the master switch is off.
/// The lit icons are the triggers that are set, in the Open Menu panel's
/// order: mouse, keyboard, trackpad. A click opens that panel.
struct SettingsTriggerStatusBar: View {
    @ObservedObject var trigger: MenuTriggerModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    @Binding var isPanelOpen: Bool

    enum State: Equatable { case ready, needsAttention, off }

    static func state(enabled: Bool, accessibilityGranted: Bool, hasMouseConflict: Bool,
                      usesAccessibility: Bool) -> State {
        guard enabled else { return .off }
        if (usesAccessibility && !accessibilityGranted) || hasMouseConflict { return .needsAttention }
        return .ready
    }

    private var state: State {
        Self.state(enabled: trigger.isEnabled, accessibilityGranted: privacy.accessibilityPermissionGranted,
                   hasMouseConflict: !trigger.mouseInputConflicts.isEmpty,
                   usesAccessibility: true)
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

    var body: some View {
        Group {
            if state == .off {
                HStack(spacing: 8) {
                    Circle().fill(Color.secondary.opacity(0.6)).frame(width: 7, height: 7)
                    Text(localized("Spinnet is off")).font(HostStyle.Font.secondary.weight(.semibold))
                    Spacer(minLength: 0)
                    Button(localized("Turn On")) { trigger.isEnabled = true }
                        .controlSize(.small)
                        .accessibilityLabel(localized("Spinnet is off. Turn it on"))
                }
                .padding(.horizontal, 14)
            } else {
                Button { isPanelOpen.toggle() } label: {
                    HStack(spacing: 2) {
                        let tint = state == .ready ? Color.green : Color.orange
                        Circle()
                            .fill(tint)
                            .frame(width: 7, height: 7)
                            .background(Circle().fill(tint.opacity(0.18)).frame(width: 13, height: 13))
                            .padding(.trailing, 7)
                        triggerChip(lit: true) { Phosphor(.mouse, size: 15) }
                        triggerChip(lit: trigger.keyboardShortcut != nil) { Phosphor(.keyboard, size: 15) }
                        triggerChip(lit: trigger.trackpadTrigger != .off) { TrackpadFingersGlyph().frame(width: 15, height: 15) }
                        if state == .needsAttention {
                            Phosphor(.warning, size: 13).foregroundStyle(.orange).padding(.leading, 6)
                        }
                        Spacer(minLength: 0)
                        Phosphor(.caretRight, size: 11)
                            .foregroundStyle(HostStyle.Chrome.tertiary)
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(HostStyle.Chrome.well(isPanelOpen ? 0.06 : 0))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(localized("Open Menu"))
                .accessibilityLabel(Self.accessibilityLabel(
                    state: state, mouse: MouseTriggerButton.displayName(for: trigger.mouseButton),
                    shortcut: trigger.keyboardShortcut?.displayValue, fingers: trigger.trackpadTrigger.fingerCount))
            }
        }
        .frame(height: 42)
        .overlay(alignment: .top) { Rectangle().fill(HostStyle.Chrome.line(0.12)).frame(height: 0.5) }
    }

    private func triggerChip<Glyph: View>(lit: Bool, @ViewBuilder glyph: () -> Glyph) -> some View {
        glyph()
            .foregroundStyle(lit ? Color.accentColor : HostStyle.Chrome.tertiary.opacity(0.6))
            .frame(width: 27, height: 24)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(lit ? Color.accentColor.opacity(0.12) : HostStyle.Chrome.well(0.05)))
            .accessibilityHidden(true)
    }
}

/// Three fingertips resting on a trackpad, as the boards draw the trackpad
/// trigger: a rounded outline with three dots, on a 24-point grid.
struct TrackpadFingersGlyph: View {
    var body: some View {
        Canvas { context, size in
            let unit = size.width / 24
            let pad = Path(roundedRect: CGRect(x: 3.5 * unit, y: 5.5 * unit, width: 17 * unit, height: 13 * unit),
                           cornerRadius: 2.6 * unit, style: .continuous)
            context.stroke(pad, with: .foreground, lineWidth: 1.6 * unit)
            for (x, y) in [(9.0, 11.2), (12.0, 10.4), (15.0, 11.2)] {
                let r = 1.15 * unit
                context.fill(Path(ellipseIn: CGRect(x: x * unit - r, y: y * unit - r, width: r * 2, height: r * 2)),
                             with: .foreground)
            }
        }
    }
}
