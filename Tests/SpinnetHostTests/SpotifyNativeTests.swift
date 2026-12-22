import XCTest
import AppKit
import Carbon
import SpinnetCore
@testable import SpinnetHost

final class SpotifyNativeTests: XCTestCase {
    func testInstalledSpotifyReadNeverPromptsOrLaunches() throws {
        let request = try XCTUnwrap(ReviewedAppInterface.interface(for: SpotifyPlayback.bundleID)).request(operation: "playback", arguments: [:])
        do {
            let result = try SpotifyAppleEvents().perform(request, allowsPrompt: false)
            XCTAssertNotNil(result.value(atPointer: "/state"))
            XCTAssertNotNil(result.value(atPointer: "/position"))
            print("SPOTIFY_NATIVE_READ: \(result)")
        } catch PluginHostServiceError.appRead(let reason) {
            throw XCTSkip("Safe native preflight: \(reason.rawValue); user Automation/Spotify state required for values")
        } catch PluginHostServiceError.automationPermissionDenied {
            throw XCTSkip("Safe native preflight: automation_permission_denied; user System Permission required")
        } catch PluginHostServiceError.externalAppMissing {
            throw XCTSkip("Safe native preflight: external_app_missing")
        }
    }
}

extension SpotifyNativeTests {
    func testInstalledSpotifyVolumeReadNeverPromptsOrChangesVolume() throws {
        let request = try XCTUnwrap(ReviewedAppInterface.interface(for: SpotifyPlayback.bundleID)).request(operation: "volume",
            arguments: [:])
        do {
            let result = try SpotifyAppleEvents().perform(request, allowsPrompt: false)
            guard case .number(let volume)? = result.value(atPointer: "/volume") else { return XCTFail("Expected Spotify volume") }
            XCTAssertTrue((0...100).contains(volume)); XCTAssertEqual(volume.rounded(), volume)
            print("SPOTIFY_NATIVE_VOLUME_READ: \(result)")
        } catch PluginHostServiceError.appRead(let reason) {
            throw XCTSkip("Safe native preflight: \(reason.rawValue)")
        } catch PluginHostServiceError.automationPermissionDenied {
            throw XCTSkip("Safe native preflight: automation_permission_denied")
        } catch PluginHostServiceError.externalAppMissing {
            throw XCTSkip("Safe native preflight: external_app_missing")
        }
    }
}


extension SpotifyNativeTests {
    func testInstalledSpotifyStateAndNestedTrackIDReadWithNextSuppressed() throws {
        // Permission preflight and real GETs only. This is not a real Next test.
        let interface = try XCTUnwrap(ReviewedAppInterface.interface(for: SpotifyPlayback.bundleID))
        let volume = try interface.request(operation: "volume", arguments: [:])
        do { _ = try SpotifyAppleEvents().perform(volume, allowsPrompt: false) }
        catch PluginHostServiceError.appRead(let reason) { throw XCTSkip("Safe native preflight: \(reason.rawValue)") }
        catch PluginHostServiceError.automationPermissionDenied { throw XCTSkip("Safe native preflight: automation_permission_denied") }
        catch PluginHostServiceError.externalAppMissing { throw XCTSkip("Safe native preflight: external_app_missing") }
        let application = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: SpotifyPlayback.bundleID).first)
        var suppressed = 0
        let adapter = SpotifyControlAppleEvents(target: NSAppleEventDescriptor(processIdentifier: application.processIdentifier), send: { event, timeout in
            let eventID = event.attributeDescriptor(forKeyword: AEKeyword(keyEventIDAttr))?.typeCodeValue
            if eventID == 0x4e657874 { suppressed += 1; return .null() }
            XCTAssertEqual(eventID, AEEventID(kAEGetData))
            guard !application.isTerminated else { throw PluginHostServiceError.appRead(.notRunning) }
            return try event.sendEvent(options: [.waitForReply, .neverInteract, .init(rawValue: UInt(kAEDontReconnect))], timeout: timeout)
        })
        let result = try adapter.perform(interface.request(operation: "next_checked", arguments: [:]))
        XCTAssertTrue(["stopped", "no_current_track", "unconfirmed", "changed"].map(JSONValue.string).contains(result.value(atPointer: "/outcome") ?? .null))
        XCTAssertLessThanOrEqual(suppressed, 1)
        print("SPOTIFY_NATIVE_READ_ONLY_NEXT_SUPPRESSED: \(result)")
    }
}

extension SpotifyNativeTests {
    /// Changes the running Spotify and changes it back; never starts playback.
    func testOptInInstalledSpotifyTogglesAndPositionRoundTrip() throws {
        guard ProcessInfo.processInfo.environment["SPOTIFY_NATIVE_CONTROLS"] == "1" else {
            throw XCTSkip("Set SPOTIFY_NATIVE_CONTROLS=1 with Spotify open to switch shuffle and repeat and back")
        }
        let interface = try XCTUnwrap(ReviewedAppInterface.interface(for: SpotifyPlayback.bundleID))
        func perform(_ operation: String, _ arguments: [String: JSONValue] = [:]) throws -> JSONValue {
            try SpotifyAppleEvents().perform(interface.request(operation: operation, arguments: arguments), allowsPrompt: false)
        }
        for (operation, pointer) in [("toggle_shuffle", "/shuffling"), ("toggle_repeat", "/repeating")] {
            let first = try perform(operation), second = try perform(operation)
            print("SPOTIFY_NATIVE_TOGGLE: \(operation) \(first) \(second)")
            guard case .bool(let on)? = first.value(atPointer: pointer) else { return XCTFail("\(operation) returned \(first)") }
            XCTAssertEqual(second.value(atPointer: pointer), .bool(!on), operation)
        }
        let forward = try perform("adjust_position", ["delta": .number(15)])
        let back = try perform("adjust_position", ["delta": .number(-15)])
        guard case .number(let later)? = forward.value(atPointer: "/position"),
              case .number(let earlier)? = back.value(atPointer: "/position") else { return XCTFail("No position") }
        XCTAssertEqual(later - earlier, 15, accuracy: 2)
    }
}
