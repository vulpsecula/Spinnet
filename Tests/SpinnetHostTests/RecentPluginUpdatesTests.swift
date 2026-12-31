import SpinnetTestSupport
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
        let defaults = TestDefaults.open()
        defaults.set(try JSONEncoder().encode(records), forKey: "plugin-updates.history")
        return PluginUpdatesModel(installed: { plugins.map(InstalledPlugin.init) }, defaults: defaults)
    }

    private func record(_ plugin: PluginManifest, to version: String?, at date: Date = Date(), failure: String? = nil) -> PluginUpdatesModel.Record {
        .init(pluginName: plugin.name, fromVersion: "1.0.0", toVersion: version, date: date, failure: failure, pluginID: plugin.id)
    }

    private func actions(open: @escaping (PluginID) -> Void = { _ in }) -> RecentPluginUpdates.Actions {
        .init(icon: { _ in .neutral }, open: open)
    }

    private func rows(_ menu: NSMenu) -> [HostMenuRow] { menu.items.compactMap { $0.view as? HostMenuRow } }

    func testHistoryUsesTheLibraryWellAndKeepsItsArtworkWhenHighlighted() throws {
        let alpha = try plugin("example.alpha", "Alpha")
        let updates = try model([record(alpha, to: "1.1.0")], plugins: [alpha])
        let icon = MenuItemIcon(symbolName: "paperplane.fill")
        let menu = RecentPluginUpdates.menu(updates, actions: .init(icon: { _ in icon }, open: { _ in }))
        let row = try XCTUnwrap(rows(menu).first)
        row.layoutSubtreeIfNeeded()
        let well = try XCTUnwrap(row.subviews.compactMap { $0 as? PluginCardIconWell }.first)
        XCTAssertEqual(well.frame.size, NSSize(width: 28, height: 28))
        XCTAssertEqual(well.layer?.cornerRadius, 7)
        XCTAssertEqual(well.icon.symbolPointSize, 17)
        XCTAssertFalse(row.subviews.contains { $0 is PluginBadgeView })
        row.isHighlighted = true
        XCTAssertEqual(well.icon.icon, icon)
        XCTAssertEqual(well.icon.tint, .controlAccentColor)
        XCTAssertEqual(well.layer?.backgroundColor?.alpha, 1)
    }

    func testFiveRecordsFitWithoutADisclosureEvenAcrossDifferentDays() throws {
        let alpha = try plugin("example.alpha", "Alpha")
        let now = Date()
        let records = try (0..<5).map { offset in
            record(alpha, to: "1.0.\(offset)", at: try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -offset, to: now)))
        }
        let menu = RecentPluginUpdates.menu(try model(records, plugins: [alpha]), actions: actions())
        XCTAssertEqual(rows(menu).count, 5)
        XCTAssertFalse(menu.items.contains { $0.isSeparatorItem || $0.title.hasPrefix("Show All") })
    }

    func testLongHistoryExpandsInPlaceWithoutLosingDatesFailuresOrActions() throws {
        let alpha = try plugin("example.alpha", "Alpha"), beta = try plugin("example.beta", "Beta")
        let missing = try plugin("example.gone", "Gone")
        let now = Date(), yesterday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: now))
        let records = [record(alpha, to: "1.5.0", at: now), record(alpha, to: "1.4.0", at: now),
                       record(alpha, to: "1.3.0", at: now), record(alpha, to: "1.2.0", at: now),
                       record(missing, to: "1.1.0", at: now), record(beta, to: nil, at: yesterday, failure: "Offline")]
            + (0..<14).map { record(alpha, to: "1.0.\($0)", at: yesterday) }
        let updates = try model(records, plugins: [alpha, beta])
        var opened: [PluginID] = []
        let parent = RecentPluginUpdates.item(updates, besides: [], actions: actions { opened.append($0) })
        XCTAssertEqual(parent.accessibilityLabel(), "Recent Updates, An update failed")
        let menu = try XCTUnwrap(parent.submenu as? RecentUpdatesMenu)
        XCTAssertEqual(rows(menu).map(\.content.title), ["Alpha", "Alpha", "Alpha", "Alpha", "Gone"])
        XCTAssertNil(menu.item(withTitle: "Yesterday"))
        XCTAssertFalse(try XCTUnwrap(menu.item(withTitle: "Gone")).isEnabled)
        let more = try XCTUnwrap(menu.item(withTitle: "Show All 20"))
        XCTAssertTrue(try XCTUnwrap(more.view).accessibilityPerformPress())
        let list = try XCTUnwrap(menu.list)
        list.layoutSubtreeIfNeeded()
        XCTAssertEqual(list.rows.count, 20)
        XCTAssertEqual(list.frame.height, 300)
        XCTAssertGreaterThan(try XCTUnwrap(list.documentView).frame.height, list.frame.height)
        XCTAssertEqual(list.documentView?.subviews.compactMap { ($0 as? HostLabel)?.text }, ["Today", "Yesterday"])
        XCTAssertFalse(list.rows[4].accessibilityPerformPress())
        XCTAssertEqual(list.rows[5].button?.accessibilityLabel(), "Check for Update: Beta")
        XCTAssertTrue(list.rows[5].accessibilityPerformPress())
        XCTAssertEqual(opened, [beta.id])
        XCTAssertEqual(more.title, "Show Fewer")
        XCTAssertTrue(try XCTUnwrap(more.view).accessibilityPerformPress())
        XCTAssertNil(menu.list)
        XCTAssertEqual(rows(menu).count, 5)
        XCTAssertEqual(more.title, "Show All 20")
        XCTAssertEqual(updates.history.count, 20)
    }

    func testExpandedHistorySupportsTheKeyboardAndReopensCollapsed() throws {
        let alpha = try plugin("example.alpha", "Alpha")
        let updates = try model((0..<10).map { record(alpha, to: "1.0.\($0)") }, plugins: [alpha])
        let menu = try XCTUnwrap(RecentPluginUpdates.menu(updates, actions: actions()) as? RecentUpdatesMenu)
        let more = try XCTUnwrap(menu.item(withTitle: "Show All 10"))
        menu.menu(menu, willHighlight: more)
        func key(_ code: UInt16, _ characters: String) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                       windowNumber: 0, context: nil, characters: characters,
                                                       charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
            XCTAssertTrue(menu.handleKey(event))
        }
        try key(36, "\r")
        let list = try XCTUnwrap(menu.list)
        list.layoutSubtreeIfNeeded()
        try key(126, "\u{F700}")
        XCTAssertEqual(list.selection, 9)
        XCTAssertGreaterThan(list.documentVisibleRect.minY, 0)
        try key(125, "\u{F701}")
        XCTAssertNil(list.selection)
        try key(125, "\u{F701}")
        XCTAssertEqual(list.selection, 0)
        menu.menuDidClose(menu)
        menu.delegate?.menuNeedsUpdate?(menu)
        XCTAssertNil(menu.list)
        XCTAssertEqual(rows(menu).count, 5)
    }

    func testNothingYetIsSaidInTheRowWhichDoesNotOpen() throws {
        let item = RecentPluginUpdates.item(try model([], plugins: []), besides: [], actions: actions())
        XCTAssertNil(item.submenu)
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.accessibilityLabel(), "Recent Updates, None yet")
    }

    func testARowNamesTheVersionAndOpensThatPlugin() throws {
        let alpha = try plugin("example.alpha", "Alpha"), beta = try plugin("example.beta", "Beta")
        let updates = try model([record(alpha, to: "1.1.0"),
                                 record(beta, to: "1.1.0", at: Date().addingTimeInterval(-86_400))], plugins: [alpha, beta])
        var opened: [PluginID] = []
        let menu = RecentPluginUpdates.menu(updates, actions: actions() { opened.append($0) })
        XCTAssertEqual(menu.items.map(\.title), ["Today", "Alpha", "Yesterday", "Beta"])
        XCTAssertEqual(rows(menu).map(\.content.news), ["1.1.0", "1.1.0"])
        menu.performActionForItem(at: 1)
        XCTAssertEqual(opened, [alpha.id])
    }

    func testOnlyAFailureStillStandingOffersRetryAndMarksTheRow() throws {
        let alpha = try plugin("example.alpha", "Alpha"), beta = try plugin("example.beta", "Beta")
        let earlier = Date().addingTimeInterval(-60)
        let updates = try model([record(alpha, to: "1.1.0"), record(alpha, to: "1.1.0", at: earlier, failure: "Offline"),
                                 record(beta, to: nil, at: earlier, failure: "Offline")], plugins: [alpha, beta])
        let menu = RecentPluginUpdates.menu(updates, actions: actions())
        XCTAssertNil(menu.items.first { $0.title.hasPrefix("Show All") })
        XCTAssertEqual(rows(menu).map { $0.button?.accessibilityLabel() }, [nil, nil, "Check for Update: Beta"])
        XCTAssertEqual(rows(menu).map(\.content.news), ["1.1.0", "1.1.0 was not installed", "Update check failed"])
        XCTAssertEqual(RecentPluginUpdates.item(updates, besides: [], actions: actions()).accessibilityLabel(),
                       "Recent Updates, An update failed")
        let settled = try model([record(alpha, to: "1.1.0")], plugins: [alpha])
        XCTAssertNil(RecentPluginUpdates.item(settled, besides: [], actions: actions()).attributedTitle)
    }
}
