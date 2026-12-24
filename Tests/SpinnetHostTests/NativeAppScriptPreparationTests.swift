import Carbon
import XCTest
import SpinnetCore
@testable import SpinnetHost

final class NativeAppScriptPreparationTests: XCTestCase {
    private let bundleID = "com.example.editor"
    private let installed = URL(fileURLWithPath: "/Applications/Example.app")

    func testLaunchPrecedesPermissionAndOnlyOnePromptIsAllowed() throws {
        var order: [String] = []
        var running = false
        let native = NativeAppScripts.Native(installed: { _ in self.installed },
            running: { _ in running }, permission: { _, prompt in
                order.append(prompt ? "prompt" : "check")
                return prompt ? noErr : -1744
            }, launch: { _ in order.append("launch"); running = true })
        XCTAssertTrue(try NativeAppScripts.prepare(bundleID, true, .init(), {}, native: native))
        XCTAssertEqual(order, ["launch", "check", "prompt"])
    }

    func testStoppedAppDoesNotPromptAndLaterCallsCannotLaunchOrPrompt() throws {
        var permissions: [Bool] = []
        var running = false
        var status: OSStatus = -1744
        let native = NativeAppScripts.Native(installed: { _ in self.installed },
            running: { _ in running }, permission: { _, prompt in
                permissions.append(prompt)
                return status
            }, launch: { _ in XCTFail("A stopped target must not be launched") })
        XCTAssertFalse(try NativeAppScripts.prepare(bundleID, false, .init(), {}, native: native))
        XCTAssertThrowsError(try NativeAppScripts.checkedTarget(bundleID, native: native)) {
            XCTAssertEqual($0 as? PluginHostServiceError, .appScriptAvailability(.notRunning))
        }
        XCTAssertEqual(permissions, [])
        running = true
        XCTAssertThrowsError(try NativeAppScripts.checkedTarget(bundleID, native: native)) {
            XCTAssertEqual($0 as? PluginHostServiceError, .appScriptAvailability(.permissionNeeded))
        }
        status = -1743
        XCTAssertThrowsError(try NativeAppScripts.checkedTarget(bundleID, native: native)) {
            guard case .automationPermissionDenied = $0 as? PluginHostServiceError else {
                return XCTFail("Expected permission denial")
            }
        }
        XCTAssertEqual(permissions, [false, false])
    }

    func testCancellationDuringLaunchPreventsPermissionQuery() throws {
        let control = ActionExecutionControl()
        let native = NativeAppScripts.Native(installed: { _ in self.installed },
            running: { _ in false }, permission: { _, _ in
                XCTFail("Cancelled launch must not check consent")
                return noErr
            }, launch: { _ in control.stop(.cancelled) })
        XCTAssertThrowsError(try NativeAppScripts.prepare(bundleID, true, control, control.checkCancellation, native: native)) {
            XCTAssertEqual($0 as? PluginRuntimeError, .cancelled)
        }
    }
}
