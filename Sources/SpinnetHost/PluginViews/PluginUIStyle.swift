import AppKit
import SpinnetCore
import SwiftUI

/// The Plugin UI System's foundations (#135): controls are native and quiet.
/// Shape comes from a fill of 6–8% of the label colour (10% in Dark), never
/// a stroke; the focus ring is three points of the accent at 45%; colour
/// belongs to content and to a field's status. Increase Contrast adds a
/// border and strengthens fills.
enum PluginUIStyle {
    static let fieldRadius: CGFloat = 9
    static let fieldHeight: CGFloat = 30
    static let buttonHeight: CGFloat = 28
    static let componentSpacing: CGFloat = 12
    static let rowSpacing: CGFloat = 8

    static func quietFill(dark: Bool) -> NSColor {
        HostStyle.quietFill(HostStyle.increaseContrast ? (dark ? 0.16 : 0.12) : (dark ? 0.10 : 0.07))
    }
}

/// A field's box: a quiet fill, the field accent's tint while the Plugin
/// reports a status, and the focus ring while focused. A change of colour is
/// animated; the field inside is never replaced, so typing keeps its caret.
struct PluginFieldBox: View {
    let accent: PluginViewAccent?
    let focused: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PluginUIStyle.fieldRadius, style: .continuous)
        let dark = colorScheme == .dark
        let tint = accent?.color
        shape
            .fill(tint.map { $0.opacity(dark ? 0.18 : 0.12) } ?? Color(nsColor: PluginUIStyle.quietFill(dark: dark)))
            .overlay {
                if HostStyle.increaseContrast {
                    shape.strokeBorder(Color.primary.opacity(0.4), lineWidth: 1)
                }
            }
            .overlay {
                if focused {
                    shape.inset(by: -3)
                        .stroke((tint ?? Color.accentColor).opacity(0.45), lineWidth: 3)
                }
            }
            .animation(.easeInOut(duration: 0.18), value: accent)
            .animation(HostMotion.settle.animation, value: focused)
    }
}

extension View {
    /// An action in a view or page: a native capsule button, the default one
    /// (what Return chooses) prominent in the accent. Native, so it keeps its
    /// keyboard and VoiceOver behaviour.
    @ViewBuilder
    func pluginActionButton(prominent: Bool = false) -> some View {
        let styled = Group {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
        if #available(macOS 14.0, *) {
            styled.buttonBorderShape(.capsule).controlSize(.large)
        } else {
            styled.controlSize(.large)
        }
    }
}

/// A key chip for an action's shortcut, as on the Detail board.
struct PluginShortcutChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
            .accessibilityHidden(true)
    }
}
