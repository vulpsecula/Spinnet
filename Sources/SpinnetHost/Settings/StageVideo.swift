import AVFoundation
import AppKit
import ImageIO

/// The light of the Menu and Appearance stage: one looping video that the
/// stage and every glass over it show from the same player, so it is
/// decoded once and all of them move together.
///
/// `StageVideo.mp4` is HEVC Main 10 at 1484 × 1058, 30 frames a second:
/// ten bits keep the soft gradients free of bands, and the source's 21
/// frames a second are blended to 30, with its first frame after its last
/// so the loop runs on without a step. `StagePoster.heic` is its first frame
/// for stages that hold still.
@MainActor
final class StageVideo {
    static let shared = StageVideo()

    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private let viewers = NSHashTable<NSView>.weakObjects()

    /// The video's frame size, which every stage fills the same way.
    nonisolated static let pictureSize = CGSize(width: 1484, height: 1058)

    /// How far the picture reaches past the stage on every side, so glass
    /// blurring the stage's edge blurs light rather than nothing. The same
    /// for every stage and glass, so they line up.
    nonisolated static let margin: CGFloat = 120

    nonisolated private static func resource(_ name: String, _ type: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: type) ?? Bundle.module.url(forResource: name, withExtension: type)
    }

    /// The video's first frame.
    nonisolated(unsafe) static let poster: CGImage? = {
        guard let url = resource("StagePoster", "heic"), // Not localized: a resource name
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }()

    /// Where the picture goes for a stage of `size`: filling the stage and
    /// its margin, centred, cropped rather than stretched.
    nonisolated static func frame(in size: CGSize, picture: CGSize) -> CGRect {
        let area = CGRect(origin: .zero, size: size).insetBy(dx: -margin, dy: -margin)
        guard picture.width > 0, picture.height > 0 else { return area }
        let scale = max(area.width / picture.width, area.height / picture.height)
        let fitted = CGSize(width: picture.width * scale, height: picture.height * scale)
        return CGRect(x: area.midX - fitted.width / 2, y: area.midY - fitted.height / 2,
                      width: fitted.width, height: fitted.height)
    }

    private init() {
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        if let url = Self.resource("StageVideo", "mp4") { // Not localized: a resource name
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        }
    }

    /// Plays while any stage showing the video is on screen and pauses
    /// when none is, keeping its place.
    func setShowing(_ showing: Bool, by view: NSView) {
        if showing { viewers.add(view) } else { viewers.remove(view) }
        if viewers.allObjects.isEmpty {
            if player.rate != 0 { player.pause() }
        } else if player.rate == 0 {
            player.play()
        }
    }
}
