import Foundation
import XCTest
@testable import SpinnetCore

final class WindowPinTests: XCTestCase {
    private func package() throws -> PluginPackage {
        let manifest = try PluginManifestLoader.decode(Data("""
        {"protocol_version":"1.0","engines":{"spinnet":"^1.0.0"},"id":"com.example.windows","name":"Windows","version":"1.0.0",
         "capabilities":["position_focused_window","pin_focused_window"],
         "capability_scopes":[{"capability":"pin_focused_window","command_ids":["pin"],"data_types":[],
                               "includes_existing_host_data":false,"https_hosts":[],"external_apps":[]}],
         "commands":[{"id":"pin","title":"Pin","execution":"host","is_configurable":false,"host_command":"window.togglePin"},
                     {"id":"restore","title":"Restore","execution":"host","is_configurable":false,"host_command":"window.restore"}]}
        """.utf8))
        return PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/windows"), manifest: manifest)
    }

    func testOnlyTheScopedCommandNeedsScreenRecording() throws {
        let manifest = try package().manifest
        XCTAssertEqual(manifest.requiredCapabilities(for: manifest.commands[0]), [.pinFocusedWindow])
        XCTAssertEqual(manifest.requiredSystemPermissions(for: manifest.commands[0]), [.accessibility, .screenRecording])
        XCTAssertEqual(manifest.requiredSystemPermissions(for: manifest.commands[1]), [.accessibility])
    }

    func testPinningNeedsItsGrantAndScreenRecordingAndNamesItsOwner() throws {
        let package = try package()
        let command = package.manifest.commands[0]
        let action = try ActionConfiguration(id: ActionID("pin"), pluginID: package.manifest.id, command: command, input: .null)
        let request = PluginRuntimeHostServiceRequest(invocationID: UUID().uuidString, actionID: action.id, requestID: UUID().uuidString,
                                                      service: .toggleFocusedWindowPin, input: .null)
        let grants = PluginCapabilityGrantStore()
        var screenRecording = false
        var owners: [PluginID] = []
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants, systemPermissionCheck: { $0 == .screenRecording ? screenRecording : true },
            windows: .init(focusedWindowPinToggler: { owners.append($0) }))

        XCTAssertThrowsError(try broker.execute(request: request, for: package, action: action)) {
            XCTAssertEqual($0 as? PluginHostServiceError, .capabilityDenied(.pinFocusedWindow))
        }
        grants.agree(to: package.manifest)
        XCTAssertThrowsError(try broker.execute(request: request, for: package, action: action)) {
            XCTAssertEqual($0 as? PluginHostServiceError, .systemPermissionDenied(.screenRecording))
        }
        XCTAssertEqual(owners, [])
        screenRecording = true
        XCTAssertEqual(try broker.execute(request: request, for: package, action: action), .null)
        XCTAssertEqual(owners, [package.manifest.id])
    }
}
