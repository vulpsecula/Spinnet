import AppKit
import AVFoundation
import Combine
import XCTest
@testable import SpinnetHost
import SpinnetCore

/// Activating Spinnet while Settings is open must not hold the main thread:
/// when an App takes too long to answer its activation, macOS hands focus
/// back to the previous App, and switching windows with ⌘` flickers
/// between the two (ddb52c0 fixed this once; the rebuilt Menu page brought
/// it back).
@MainActor
final class SettingsActivationTests: XCTestCase {
    /// The Editor Mode Menu shows a bitmap it draws itself instead of
    /// drawing into its layer, which on an extended-range display Core
    /// Animation rasterized in half floats for about 300 ms a frame.
    func testTheEditorModeMenuShowsItsOwnBitmap() {
        let editor = RadialMenuView(slots: [.empty, .empty, .empty], mode: .editor)
        editor.frame = NSRect(x: 0, y: 0, width: 320, height: 320)
        editor.wantsLayer = true
        XCTAssertTrue(editor.wantsUpdateLayer)
        editor.updateLayer()
        XCTAssertNotNil(editor.layer?.contents, "The layer shows the Menu's bitmap")

        XCTAssertFalse(RadialMenuView(slots: [.empty], mode: .runtime).wantsUpdateLayer)
    }

    /// Listing the running Apps asks each for its name; without Mac Mouse
    /// Fix claiming the button there is nothing to match them against.
    func testMouseConflictsListRunningAppsOnlyWhenMacMouseFixClaimsTheButton() {
        var listed = 0
        let detector = MouseInputConflictDetector(runningApplications: {
            listed += 1
            return []
        }, macMouseFixConfigurationData: { nil })

        XCTAssertEqual(detector.detect(mouseButton: 3, openingDelay: 0), [])
        XCTAssertEqual(listed, 0)
    }

    /// Every App activation refreshes what Settings shows; with nothing
    /// changed, nothing is published, so the window is not redrawn.
    func testRefreshingOnActivationPublishesNothingWhenNothingChanged() throws {
        let editor = HostConfigurationEditor(registry: PluginRegistry(), configuration: try HostConfiguration(
            actions: [], menu: MenuConfiguration(slots: Array(repeating: .empty, count: 8))))
        let controller = SettingsWindowController(editor: editor)
        defer { controller.close() }
        let model = controller.model
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        var published: [String] = []
        var observations = Set<AnyCancellable>()
        model.trigger.objectWillChange.sink { published.append("trigger") }.store(in: &observations)
        model.privacy.objectWillChange.sink { published.append("privacy") }.store(in: &observations)
        model.menuEditor.objectWillChange.sink { published.append("menuEditor") }.store(in: &observations)

        controller.refreshForApplicationActivation()
        model.trigger.refreshConflicts()
        model.menuEditor.refreshMenuSlots()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        XCTAssertEqual(published, [])
    }

    /// The stage's videos and posters ship with the Host: missing, they
    /// would leave the Menu and Appearance stage empty.
    func testTheStageVideosAndTheirPostersShipWithTheHost() async throws {
        for (dark, name) in [(false, "StageVideo"), (true, "StageVideoDark")] {
            let poster = try XCTUnwrap(StageVideo.poster(dark: dark), name)
            XCTAssertEqual(CGSize(width: poster.width, height: poster.height), StageVideo.pictureSize, name)
            let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "mp4"))
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let track = try XCTUnwrap(tracks.first)
            let duration = try await asset.load(.duration).seconds
            XCTAssertEqual(duration, 24, accuracy: 0.05, name)
            let size = try await track.load(.naturalSize)
            XCTAssertEqual(size, StageVideo.pictureSize, name)
            let formats = try await track.load(.formatDescriptions)
            XCTAssertEqual(formats.first.map(CMFormatDescriptionGetMediaSubType), kCMVideoCodecType_HEVC, name)
            let frameRate = try await track.load(.nominalFrameRate)
            XCTAssertEqual(frameRate, 30, accuracy: 0.5, name)
        }
    }

    /// The Dark picture is nearly black, so a dark Menu on the Dark theme's
    /// tile could not be seen: its Menu has to stand out from the light.
    func testTheDarkThemeTileShowsItsMenu() throws {
        let size = NSSize(width: 84, height: 40)
        let tile = AppearanceThemePicture(theme: .dark)
        tile.frame = NSRect(origin: .zero, size: size)
        let bitmap = try XCTUnwrap(tile.bitmapImageRepForCachingDisplay(in: tile.bounds))
        tile.cacheDisplay(in: tile.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / size.width
        func brightness(_ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
            try XCTUnwrap(bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB)).brightnessComponent
        }
        // On the key right of the Hub, and just outside the Menu.
        XCTAssertGreaterThan(try brightness(55, 20) - brightness(66, 20), 0.15)
    }

    /// The old video only swayed a few points in place, so the stage looked
    /// still. Two seconds on, the light has to have visibly moved, in Dark
    /// as in Light.
    func testTheStageLightVisiblyFlows() async throws {
        for name in ["StageVideo", "StageVideoDark"] {
            let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "mp4"))
            let frames = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            frames.requestedTimeToleranceBefore = .zero
            frames.requestedTimeToleranceAfter = .zero
            func grey(at seconds: Double) async throws -> [UInt8] {
                let image = try await frames.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
                var pixels = [UInt8](repeating: 0, count: 86 * 102)
                try pixels.withUnsafeMutableBytes { bytes in
                    let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 86, height: 102,
                                                          bitsPerComponent: 8, bytesPerRow: 86,
                                                          space: CGColorSpaceCreateDeviceGray(),
                                                          bitmapInfo: CGImageAlphaInfo.none.rawValue))
                    context.draw(image, in: CGRect(x: 0, y: 0, width: 86, height: 102))
                }
                return pixels
            }
            for start in [0.0, 8, 16] {
                let before = try await grey(at: start), after = try await grey(at: start + 2)
                let change = zip(before, after).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
                XCTAssertGreaterThan(Double(change) / Double(before.count), 4, "\(name) at \(start) s")
            }
        }
    }
}
