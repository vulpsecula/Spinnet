import AppKit
import Carbon
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class MenuAvailabilityRefreshTests: XCTestCase {
    func testSideClickRemainsOpenAfterPassiveConnectionRefresh() throws {
        try replay()
    }

    func testSideClickWithoutDragModeRemainsOpenAfterPassiveConnectionRefresh() throws {
        try replay(mouseClickDragEnabled: false)
    }

    func testDirectOpenRemainsOpenAfterPassiveConnectionRefresh() throws {
        try replay(directOpen: true)
    }

    func testAvailabilityChangesKeepGestureSelectionWhileAChangedCompositionDismisses() throws {
        _ = NSApplication.shared
        let actionID = ActionID("connection-action")
        let configuration = try MenuItemConfiguration(primaryActionID: actionID)
        var available = true
        var removed = false
        func makeSlots() -> [MenuSlotPresentation] {
            removed ? [.empty] : [.occupied(MenuItemPresentation(configuration: configuration,
                primaryAction: MenuActionPresentation(actionID: actionID, title: "Control",
                    availability: available ? .available : .unavailable(.externalAppConnectionRequired("App"))),
                alternateActions: []))]
        }
        let menu = MenuPresentationController(items: makeSlots())
        menu.onRefresh = { _ in makeSlots() }
        defer { menu.dismiss() }
        let screen = try XCTUnwrap(NSScreen.main)
        let pointer = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        menu.open(at: pointer)
        let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
        let view = try XCTUnwrap(panel.contentView?.subviews.compactMap { $0 as? RadialMenuView }.first)
        let frame = panel.frame
        menu.updateGesture(at: CGPoint(x: frame.midX, y: frame.midY + 90))
        XCTAssertEqual(view.selectedIndex, 0)
        var dismissals = 0
        menu.onDismiss = { dismissals += 1 }

        available = false
        menu.refresh()

        XCTAssertTrue(menu.isOpen)
        XCTAssertEqual(panel.frame, frame)
        XCTAssertEqual(view.selectedIndex, 0, "Passive availability must not clear the user's current gesture")
        XCTAssertEqual(dismissals, 0)
        XCTAssertFalse(try XCTUnwrap(menu.makeActionMenu(for: 0)?.items.first).isEnabled)
        available = true
        menu.refresh()
        XCTAssertTrue(try XCTUnwrap(menu.makeActionMenu(for: 0)?.items.first).isEnabled)

        removed = true
        menu.refresh()
        XCTAssertFalse(menu.isOpen)
        XCTAssertEqual(dismissals, 1, "Configuration replacement keeps its existing dismissal semantics")
    }

    /// A website icon that arrives while the Menu is open joins it in place.
    func testAnArrivingIconIsDrawnWithoutClosingTheMenu() throws {
        _ = NSApplication.shared
        let configuration = try MenuItemConfiguration(primaryActionID: ActionID("website"))
        let picture = MenuItemIcon.Picture(url: URL(fileURLWithPath: "/tmp/website-icon.png"), darkURL: nil, isTemplate: false)
        var icon = MenuItemIcon(symbolName: "globe")
        let menu = MenuPresentationController(items: [])
        menu.onRefresh = { _ in
            [.occupied(MenuItemPresentation(configuration: configuration,
                primaryAction: MenuActionPresentation(actionID: ActionID("website"), title: "Website", availability: .available),
                alternateActions: [], icon: icon))]
        }
        defer { menu.dismiss() }
        let screen = try XCTUnwrap(NSScreen.main)
        menu.open(at: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
        let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
        let view = try XCTUnwrap(panel.contentView?.subviews.compactMap { $0 as? RadialMenuView }.first)
        menu.updateGesture(at: CGPoint(x: panel.frame.midX, y: panel.frame.midY + 90))

        icon = MenuItemIcon(picture: picture)
        menu.refresh()

        XCTAssertTrue(menu.isOpen)
        XCTAssertEqual(view.selectedIndex, 0)
        XCTAssertEqual(view.slots[0].item?.icon.picture, picture)
    }

    private func replay(mouseClickDragEnabled: Bool = true, directOpen: Bool = false) throws {
        _ = NSApplication.shared
        let manifest = try PluginManifestLoader.decode(Data("""
        {"engines":{"spinnet":"^1.0.0"},"protocol_version":"1.0","id":"test.connection","name":"Connection","version":"1.0",

        "external_app_connections":[{"bundle_id":"com.spotify.client","command_ids":["control"]}],
        "app_scripts":[{"id":"control","file":"control.applescript","bundle_id":"com.spotify.client","command_ids":["control"]}],
        "capabilities":["control_external_app"],
        "capability_scopes":[{"capability":"control_external_app","command_ids":["control"],"data_types":[],"includes_existing_host_data":false,"https_hosts":[],"external_apps":[{"bundle_id":"com.spotify.client","name":"Spotify","scripting":true}]}],
        "preset":{"readiness":"ready_to_use","is_configurable":true,"default_primary_command_id":"control"},
        "commands":[{"id":"control","title":"Control","execution":"javascript","script":"control.js","is_configurable":false}]}
        """.utf8))
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        let service = HostExternalAppConnections(adapter: ExternalAppConnectionAdapter(native: .init(
            installed: { _ in true }, running: { _ in false },
            permission: { _, _ in noErr })))
        let registry = PluginRegistry(grantStore: grants, externalAppExists: { _ in true },
            externalAppConnectionStatus: { service.status($0) })
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/connection-host-test"), manifest: manifest))
        let check = try XCTUnwrap(registry.externalAppConnectionChecks(for: manifest.id).first)
        let slots: [MenuSlotPresentation] = [.empty, .empty, .empty]
        let menu = MenuPresentationController(items: slots)
        defer {
            service.onChange = nil
            menu.onRefresh = nil
            menu.dismiss()
        }
        let screen = try XCTUnwrap(NSScreen.main)
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        menu.onRefresh = { _ in _ = service.status(check); return slots }
        // Exercise the passive refresh entry used by ApplicationDelegate.
        let refreshed = expectation(description: "Passive connection refresh completes")
        var didFulfill = false
        service.onChange = {
            menu.refresh()
            if !didFulfill { didFulfill = true; refreshed.fulfill() }
        }
        let trigger = GlobalTriggerController(mouseButtonStateCheck: { _ in false })
        trigger.configuration = MenuTriggerConfiguration(mouseButton: 3, mouseClickDragEnabled: mouseClickDragEnabled)
        trigger.onInvoke = {
            if menu.isOpen { menu.dismiss() } else { menu.open(at: point) }
        }
        func click() throws {
            if directOpen { menu.open(at: point); return }
            for type in [CGEventType.otherMouseDown, .otherMouseUp] {
                let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type,
                    mouseCursorPosition: point, mouseButton: .center))
                event.setIntegerValueField(.mouseEventButtonNumber, value: 3)
                _ = trigger.interceptMouseEvent(type: type, event: event)
            }
        }
        try click()
        XCTAssertTrue(menu.isOpen, "Side click initially opens the Menu")
        wait(for: [refreshed], timeout: 2)
        XCTAssertTrue(menu.isOpen, "Menu must remain open after passive connection refresh")
        // Close only if still open, then repeat with the newly cached status.
        menu.dismiss()
        try click()
        XCTAssertTrue(menu.isOpen, "The following click opens the Menu with cached connection status")
    }
}
