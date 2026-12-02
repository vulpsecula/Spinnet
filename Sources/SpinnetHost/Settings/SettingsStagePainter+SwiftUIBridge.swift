import SwiftUI

/// The Menu and Appearance stage with its video playing, or the glass over
/// it: every one shows the same player, blurred for glass, so the light
/// seen through a panel is always the light behind it. Core Animation and
/// the video decoder draw it, so the window draws nothing per frame. Still
/// under Reduce Motion and while frozen for snapshots: the video's first
/// frame.
struct FlowingStage: View {
    @Environment(\.displayScale) private var displayScale
    let size: CGSize
    let dark: Bool
    var blur: CGFloat = 0
    var saturation: Double = 1

    /// Holds every flowing stage still, as the boards draw it.
    @MainActor static var isFrozen = false

    var body: some View {
        if FlowingStageLayerView.isStill {
            if let image = SettingsStagePainter.image(size: size, scale: displayScale, dark: dark, blur: blur,
                                                      saturation: CGFloat(saturation)) {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .frame(width: size.width, height: size.height)
            }
        } else {
            FlowingStageRepresentable(stage: .init(size: size, dark: dark, blur: blur, saturation: saturation))
                .frame(width: size.width, height: size.height)
        }
    }
}

private struct FlowingStageRepresentable: NSViewRepresentable {
    let stage: FlowingStageLayerView.Stage

    func makeNSView(context: Context) -> FlowingStageLayerView {
        let view = FlowingStageLayerView()
        view.stage = stage
        return view
    }

    func updateNSView(_ view: FlowingStageLayerView, context: Context) {
        if view.stage != stage { view.stage = stage }
    }
}
