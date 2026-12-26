import AVFoundation
import AppKit
import ImageIO

/// The stage and every glass over it show the same player, so the video is
/// decoded once and all of them move together. Rendered by
/// `script/render_stage_video.swift`.
@MainActor
final class StageVideo {
    private static let light = StageVideo(dark: false)
    private static let dark = StageVideo(dark: true)
    static func shared(dark: Bool) -> StageVideo { dark ? Self.dark : light }

    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private let viewers = NSHashTable<NSView>.weakObjects()

    nonisolated static let pictureSize = CGSize(width: 862, height: 1020)

    /// How far the picture reaches past the stage on every side, so glass
    /// blurring the stage's edge blurs light rather than nothing. The same
    /// for every stage and glass, so they line up.
    nonisolated static let margin: CGFloat = 120

    nonisolated private static func resource(_ name: String, _ type: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: type) ?? Bundle.module.url(forResource: name, withExtension: type)
    }

    nonisolated private static let lightPoster = readPoster("StagePoster") // Not localized: a resource name
    nonisolated private static let darkPoster = readPoster("StagePosterDark") // Not localized: a resource name

    nonisolated static func poster(dark: Bool) -> CGImage? { dark ? darkPoster : lightPoster }

    nonisolated private static func readPoster(_ name: String) -> CGImage? {
        guard let url = resource(name, "jpg"), // Not localized: a file type
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    nonisolated static func frame(in size: CGSize, picture: CGSize) -> CGRect {
        let area = CGRect(origin: .zero, size: size).insetBy(dx: -margin, dy: -margin)
        guard picture.width > 0, picture.height > 0 else { return area }
        let scale = max(area.width / picture.width, area.height / picture.height)
        let fitted = CGSize(width: picture.width * scale, height: picture.height * scale)
        return CGRect(x: area.midX - fitted.width / 2, y: area.midY - fitted.height / 2,
                      width: fitted.width, height: fitted.height)
    }

    private init(dark: Bool) {
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        if let url = Self.resource(dark ? "StageVideoDark" : "StageVideo", "mp4") { // Not localized: a resource name
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        }
    }

    func setShowing(_ showing: Bool, by view: NSView) {
        if showing { viewers.add(view) } else { viewers.remove(view) }
        if viewers.allObjects.isEmpty {
            if player.rate != 0 { player.pause() }
        } else if player.rate == 0 {
            player.play()
        }
    }
}
