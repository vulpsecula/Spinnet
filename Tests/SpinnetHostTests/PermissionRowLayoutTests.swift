import AppKit
import XCTest
@testable import SpinnetHost

@MainActor
final class PermissionRowLayoutTests: XCTestCase {
    /// The System Permissions rows show each status under the permission's
    /// name and their buttons at one width, so the right edge lines up.
    func testStatusSitsUnderTheNameAndButtonsShareOneWidth() throws {
        let column = PermissionActionColumn()
        let rows = [("Accessibility", "Granted", "Open Accessibility Settings"),
                    ("Background Operations", "Homebrew needs it", "Enable for Spinnet")].map { title, status, action in
            let row = PermissionRowView(tile: .init(icon: .handPalm), title: title) {}
            row.actionColumn = column
            row.update(status: status, tone: .good, actionTitle: action)
            return (row, title)
        }
        var buttons: [NSRect] = []
        for (row, title) in rows {
            row.frame = NSRect(x: 0, y: 0, width: 560, height: row.contentHeight(forWidth: 560))
            row.layoutSubtreeIfNeeded()
            let button = try XCTUnwrap(row.subviews.first { $0 is PanelPillButton })
            buttons.append(button.frame)
            let name = try XCTUnwrap(row.subviews.compactMap { $0 as? HostLabel }.first { $0.text == title })
            let status = try XCTUnwrap(row.subviews.first { $0.accessibilityRole() == .staticText && !($0 is HostLabel) })
            XCTAssertGreaterThanOrEqual(status.frame.minY, name.frame.maxY, "The status is under the name")
            XCTAssertEqual(status.frame.minX, name.frame.minX, "The status starts where the name does")
        }
        XCTAssertEqual(buttons[0].width, buttons[1].width, "Both buttons take the widest's width")
        XCTAssertEqual(buttons[0].maxX, buttons[1].maxX)
    }

    /// The buttons say only the action, Open Settings… when granted and an
    /// accent-filled Enable… when not, in one column 128 wide; VoiceOver
    /// still hears the full title (Settings-Privacy board).
    func testButtonsSayOnlyTheActionInOne128WideColumn() throws {
        let column = PermissionActionColumn()
        let rows = [(true, "Open Accessibility Settings"), (false, "Enable Screen Recording")].map { granted, full in
            let row = PermissionRowView(tile: .init(icon: .handPalm), title: "Permission") {}
            row.actionColumn = column
            row.update(status: granted ? "Granted" : "Screenshot needs it", tone: granted ? .good : .attention,
                       actionTitle: full, buttonTitle: granted ? "Open Settings" : "Enable", prominent: !granted)
            row.frame = NSRect(x: 0, y: 0, width: 560, height: row.contentHeight(forWidth: 560))
            row.layoutSubtreeIfNeeded()
            return row
        }
        let buttons = try rows.map { try XCTUnwrap($0.subviews.compactMap { $0 as? PanelPillButton }.first) }
        XCTAssertEqual(buttons.map(\.title), ["Open Settings", "Enable"])
        XCTAssertEqual(buttons.map(\.prominent), [false, true])
        XCTAssertEqual(buttons.map(\.frame.width), [128, 128])
        XCTAssertEqual(buttons.map { $0.accessibilityLabel() }, ["Open Accessibility Settings", "Enable Screen Recording"])
    }

    func testBackgroundOperationsButtonSaysOnlyTheAction() {
        XCTAssertEqual(HostBackgroundOperationsStatus.notEnabled.permissionButtonTitle, "Enable")
        XCTAssertTrue(HostBackgroundOperationsStatus.notEnabled.asksToEnable)
        XCTAssertEqual(HostBackgroundOperationsStatus.enabled.permissionButtonTitle, "Open Settings")
        XCTAssertFalse(HostBackgroundOperationsStatus.enabled.asksToEnable)
        XCTAssertEqual(HostBackgroundOperationsStatus.notEnabled.permissionActionTitle, "Enable for Spinnet")
    }
}
