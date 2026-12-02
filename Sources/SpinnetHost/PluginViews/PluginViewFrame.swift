import SpinnetCore
import SwiftUI

/// The Host's frame around every Plugin View (#137, Host canvas "Plugin View
/// frame"): the shared title bar with Close, title and Pin, the subtitle, a
/// two-point busy line, inline errors with their repair, the insertion target
/// line at the foot and the toast. The content between is the Plugin UI
/// System's.
struct PluginFrameTitleBar: View {
    let title: String
    let subtitle: String?
    let isPinned: Bool
    let togglePin: () -> Void
    let close: () -> Void
    let isBusy: Bool
    let operationBusy: String?

    var body: some View {
        VStack(spacing: 0) {
            SwiftUIHostTitleBar(
                title: title, subtitle: subtitle,
                closeLabel: PluginViewModel.closeLabel, closeHelp: localized("Close (Esc)"), close: close,
                pin: .init(isPinned: isPinned, label: PluginViewModel.pinLabel(isPinned),
                           help: isPinned ? localized("Unpin") : localized("Keep this view open"), toggle: togglePin)
            )
            PluginFrameBusyLine(isBusy: isBusy || operationBusy != nil)
                .accessibilityElement()
                .accessibilityLabel(isBusy ? PluginViewModel.busyLabel : operationBusy ?? "")
                .accessibilityHidden(!isBusy && operationBusy == nil)
                .help(operationBusy ?? "")
        }
    }
}

/// Two points of accent under the title bar while an event runs. It sweeps
/// unless Reduce Motion is on; the space is kept when idle so nothing moves.
struct PluginFrameBusyLine: View {
    let isBusy: Bool
    @State private var phase: CGFloat = -0.4

    var body: some View {
        GeometryReader { proxy in
            if isBusy {
                if HostStyle.reduceMotion {
                    Rectangle().fill(Color.accentColor)
                } else {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.25))
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.accentColor)
                                .frame(width: proxy.size.width * 0.4)
                                .offset(x: proxy.size.width * phase)
                        }
                        .clipped()
                        .onAppear {
                            phase = -0.4
                            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { phase = 1 }
                        }
                }
            }
        }
        .frame(height: 2)
        .transition(.opacity)
        .animation(HostMotion.settle.animation, value: isBusy)
    }
}

/// A refused Capability or a failed event: an orange-tinted banner that keeps
/// the view, with the repair beside it.
struct PluginFrameErrorBanner: View {
    let message: String
    let guidance: String?
    let repairTitle: String?
    let repair: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(message)
                    .font(SwiftUIHostStyle.Font.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(message)
            }
            if let repairTitle {
                HStack(spacing: 8) {
                    if let guidance {
                        Text(guidance).font(SwiftUIHostStyle.Font.secondary).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button(repairTitle, action: repair)
                        .buttonStyle(HostCapsuleButtonStyle())
                        .accessibilityLabel(repairTitle)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: HostStyle.Radius.chip, style: .continuous))
    }
}

/// The App insertion would go to: one non-interactive line of Host text at
/// the frame's foot, read by VoiceOver as text. The Plugin never learns it.
struct PluginFrameTargetLine: View {
    let line: String

    var body: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.6)
            Label(line, systemImage: "character.cursor.ibeam")
                .font(SwiftUIHostStyle.Font.secondary)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 36)
                .padding(.horizontal, HostStyle.Space.l)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line)
        .accessibilityAddTraits(.isStaticText)
    }
}

/// The toast inside a view: an inverse chip near the foot.
struct PluginFrameToast: View {
    let text: String?

    var body: some View {
        if let text {
            SwiftUIHostToastChip(text: text, systemImage: nil)
                .padding(.bottom, 12)
                .accessibilityLabel(text)
                .transition(HostStyle.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94)))
        }
    }
}
