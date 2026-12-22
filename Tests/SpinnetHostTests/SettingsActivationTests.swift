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

    /// The stage's video, a rendering of the Design boards' wallpaper, ships
    /// with the Host: missing, it would leave the Menu and Appearance stage
    /// empty.
    func testTheStageVideoAndItsPosterShipWithTheHost() async throws {
        XCTAssertNotNil(StageVideo.poster)
        let url = try XCTUnwrap(Bundle.module.url(forResource: "StageVideo", withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 48, accuracy: 0.05)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, StageVideo.pictureSize)
        let formats = try await track.load(.formatDescriptions)
        XCTAssertEqual(formats.first.map(CMFormatDescriptionGetMediaSubType), kCMVideoCodecType_H264)
        let frameRate = try await track.load(.nominalFrameRate)
        XCTAssertEqual(frameRate, 24, accuracy: 0.5)
    }
}
