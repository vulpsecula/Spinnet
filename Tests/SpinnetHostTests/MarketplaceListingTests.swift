import AppKit
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

/// Marketplace lists the repository's releases as soon as it is shown. It
/// used to ask before the repository model was open, which ignored the
/// request and left "Loading Plugins…" on screen for good.
@MainActor
final class MarketplaceListingTests: XCTestCase {
    func testListingKeepsTheWinningReleasesOptionalDetails() throws {
        let source = try PluginUpdateSource(github: "example/plugins")
        let transport = RecordedGitHubTransport()
        func release(_ id: String, version: String) -> [String: Any] {
            let tag = "\(id)/v\(version)"
            let asset = "\(id).spinnetplugin.zip"
            return ["tag_name": tag, "assets": [["name": asset,
                    "browser_download_url": "https://github.com/example/plugins/releases/download/\(tag)/\(asset)"]]]
        }
        let id = "com.example.dictionary"
        let releaseURL = "https://github.com/example/plugins/releases/tag/\(id)/v2.0.0"
        var latest = release(id, version: "2.0.0")
        latest["published_at"] = "2026-12-03T10:30:00Z"
        latest["body"] = "  Look up selected text.\n"
        latest["html_url"] = releaseURL
        var other = release("com.example.other", version: "1.0.0")
        other["published_at"] = "unknown"
        other["body"] = " "
        other["html_url"] = "https://example.com/unrelated"
        let response = try JSONSerialization.data(withJSONObject: [release(id, version: "1.0.0"), latest, other])
        transport.answer("https://api.github.com/repos/example/plugins/releases?per_page=100&page=1", body: response)

        let result = try PluginRepositoryBrowser(transport: transport).list(source)
        let plugin = try XCTUnwrap(result.plugins.first { $0.id == PluginID(id) })
        XCTAssertEqual(plugin.version, "2.0.0")
        XCTAssertEqual(plugin.publishedAt, ISO8601DateFormatter().date(from: "2026-12-03T10:30:00Z"))
        XCTAssertEqual(plugin.releaseNotes, "Look up selected text.")
        XCTAssertEqual(plugin.releaseURL, URL(string: releaseURL))
        let withoutDetails = try XCTUnwrap(result.plugins.first { $0.id == PluginID("com.example.other") })
        XCTAssertNil(withoutDetails.publishedAt)
        XCTAssertNil(withoutDetails.releaseNotes)
        XCTAssertNil(withoutDetails.releaseURL)
    }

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
