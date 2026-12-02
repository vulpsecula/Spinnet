import SwiftUI

/// Under the Menu while a Slot is dragged: where letting go removes it. It
/// rises from the stage's foot as the drag starts and turns red once the
/// Slot is off the Menu, as the drag design draws it.
struct SlotRemoveWell: View {
    let isHot: Bool
    let stageSize: CGSize
    @Environment(\.colorScheme) private var colorScheme

    private var red: Color {
        colorScheme == .dark ? Color(hex: 0xFF8A8E) : Color(hex: 0xB3261E)
    }

    var body: some View {
        HStack(spacing: 8) {
            Phosphor(.trash, size: 18)
            Text(localized("Release to remove"))
                .hostFont(size: 13, weight: .semibold)
        }
        .foregroundStyle(isHot ? Color.white : red)
        .padding(.horizontal, 20)
        .frame(height: 44)
        .background {
            ZStack {
                StageGlass(stageSize: stageSize, cornerRadius: 22, veil: colorScheme == .dark ? 0.3 : 0.42,
                           blur: 20, saturation: 1.4)
                Capsule().fill(Color(hex: 0xE5484D).opacity(isHot ? 0.92 : 0))
            }
        }
        .overlay(Capsule().strokeBorder(Color(hex: 0xE5484D).opacity(isHot ? 0 : 0.35), lineWidth: 1))
        .clipShape(Capsule())
        .shadow(color: Color.black.opacity(isHot ? 0.18 : 0.08), radius: 10, y: 6)
        .scaleEffect(isHot ? 1.08 : 1)
        .animation(HostMotion.settle.animation, value: isHot)
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(localized("Release to remove"))
    }
}

/// After a Slot is removed by dragging it off the Menu: what went, and
/// Undo, for a few seconds at the stage's foot.
struct SlotRemovalToast: View {
    let message: String
    let undo: () -> Void
    @State private var undoHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Text(message)
                .hostFont(size: 12.5, weight: .medium)
                .foregroundStyle(Color.white)
                .lineLimit(1)
            Button(action: undo) {
                Text(localized("Undo"))
                    .hostFont(size: 12.5, weight: .semibold)
                    .foregroundStyle(Color(hex: 0x73B8FF))
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(Color.white.opacity(undoHovered ? 0.1 : 0)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { undoHovered = $0 }
            .accessibilityLabel(localized("Undo"))
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(height: 36)
        .background(Capsule().fill(Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255).opacity(0.9)))
        .shadow(color: Color.black.opacity(0.25), radius: 15, y: 10)
        .fixedSize()
        .accessibilityElement(children: .contain)
    }
}
