import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class RecentPluginUpdatesTests: XCTestCase {
    private func plugin(_ id: String, _ name: String, version: String = "1.1.0", updates: Bool = true) throws -> PluginManifest {
        try PluginManifest(id: PluginID(id), name: name, version: version, capabilities: [], commands: [CommandDeclaration(id: CommandID("\(id).run"), title: "Run", execution: .javascript, script: "run.js")],
                           updateSource: updates ? PluginUpdateSource(github: "example/plugins") : nil)
    }

    private func model(_ records: [PluginUpdatesModel.Record], plugins: [PluginManifest]) throws -> PluginUpdatesModel {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        defaults.set(try JSONEncoder().encode(records), forKey: "plugin-updates.history")
        return PluginUpdatesModel(manifests: { plugins }, defaults: defaults)
    }

    private func record(_ plugin: PluginManifest, to version: String?, at date: Date = Date(), failure: String? = nil,
                        undecided: Bool = false) -> PluginUpdatesModel.Record {
        .init(pluginName: plugin.name, fromVersion: "1.0.0", toVersion: version, date: date, failure: failure,
              leftNewAccessUndecided: undecided, pluginID: plugin.id)
    }

    private func actions(asks: Bool = false, open: @escaping (PluginID) -> Void = { _ in }) -> RecentPluginUpdates.Actions {
        .init(icon: { _ in .neutral }, asksForAccess: { _ in asks }, open: open)
    }

    private func rows(_ menu: NSMenu) -> [HostMenuRow] { menu.items.compactMap { $0.view as? HostMenuRow } }

    func testNothingYetIsSaidInTheRowWhichDoesNotOpen() throws {
        let item = RecentPluginUpdates.item(try model([], plugins: []), besides: [], actions: actions())
        XCTAssertNil(item.submenu)
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.accessibilityLabel(), "Recent Updates, None yet")
    }

    func testARowNamesTheVersionAndOpensThatPlugin() throws {
        let alpha = try plugin("example.alpha", "Alpha"), beta = try plugin("example.beta", "Beta")
        let updates = try model([record(alpha, to: "1.1.0", undecided: true),
                                 record(beta, to: "1.1.0", at: Date().addingTimeInterval(-86_400))], plugins: [alpha, beta])
        var opened: [PluginID] = []
        let menu = RecentPluginUpdates.menu(updates, actions: actions(asks: true) { opened.append($0) })
        XCTAssertEqual(menu.items.map(\.title), ["Today", "Alpha", "Yesterday", "Beta"])
        XCTAssertEqual(rows(menu).map(\.content.news), ["1.1.0, asks for more access", "1.1.0"])
        menu.performActionForItem(at: 1)
        XCTAssertEqual(opened, [alpha.id])
    }

    func testOnlyAFailureStillStandingOffersRetryAndMarksTheRow() throws {
        let alpha = try plugin("example.alpha", "Alpha"), beta = try plugin("example.beta", "Beta")
        let earlier = Date().addingTimeInterval(-60)
        let updates = try model([record(alpha, to: "1.1.0"), record(alpha, to: "1.1.0", at: earlier, failure: "Offline"),
                                 record(beta, to: nil, at: earlier, failure: "Offline")], plugins: [alpha, beta])
        let menu = RecentPluginUpdates.menu(updates, actions: actions())
        XCTAssertEqual(rows(menu).map { $0.button?.accessibilityLabel() }, [nil, nil, "Check for Update: Beta"])
        XCTAssertEqual(rows(menu).map(\.content.news), ["1.1.0", "1.1.0 was not installed", "Update check failed"])
        XCTAssertEqual(RecentPluginUpdates.item(updates, besides: [], actions: actions()).accessibilityLabel(),
                       "Recent Updates, An update failed")
        let settled = try model([record(alpha, to: "1.1.0")], plugins: [alpha])
        XCTAssertNil(RecentPluginUpdates.item(settled, besides: [], actions: actions()).attributedTitle)
    }
}
