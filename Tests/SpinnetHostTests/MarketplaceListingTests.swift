import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

/// Marketplace lists the repository's releases as soon as it is shown. It
/// used to ask before the repository model was open, which ignored the
/// request and left "Loading Plugins…" on screen for good.
@MainActor
final class MarketplaceListingTests: XCTestCase {
    func testShowingMarketplaceListsTheRepository() throws {
        _ = NSApplication.shared
        let editor = HostConfigurationEditor(registry: PluginRegistry(), configuration: try HostConfiguration(
            actions: [], menu: MenuConfiguration(slots: [.empty, .empty])))
        let controller = SettingsWindowController(editor: editor)
        defer { controller.close() }
        let listing = PluginRepositoryListing(plugins: [
            PublishedPlugin(id: PluginID(rawValue: "com.example.published"), releaseTitle: "Published", version: "1.0.0")
        ], isTruncated: false)
        var requests = 0
        let repositories = controller.model.pluginRepositories
        repositories.listReleases = { _, _ in requests += 1; return listing }
        repositories.runListingInBackground = { $0() }
        repositories.deliver = { $0() }

        controller.select(page: .menu)
        controller.model.pluginsPanelTab = .marketplace
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        XCTAssertEqual(repositories.listing, .loaded(listing), "Shown, Marketplace lists the repository")
        XCTAssertEqual(requests, 1)

        // Back to Library and to Marketplace again: the listing stays and
        // Refresh asks again.
        controller.model.pluginsPanelTab = .library
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        controller.model.pluginsPanelTab = .marketplace
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(repositories.listing, .loaded(listing))
        repositories.refresh()
        XCTAssertEqual(requests, 2, "Refresh lists the repository again")
    }
}
