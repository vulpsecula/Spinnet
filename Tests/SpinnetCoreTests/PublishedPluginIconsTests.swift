import AppKit
import SpinnetTestSupport
import XCTest
@testable import SpinnetCore

final class PublishedPluginIconsTests: XCTestCase {
    private var directory: URL!
    private var transport: RecordedGitHubTransport!
    private var icons: PublishedPluginIcons!
    private var source: PluginUpdateSource { try! PluginUpdateSource(github: PluginReleaseFixture.repository) }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        transport = RecordedGitHubTransport()
        icons = PublishedPluginIcons(transport: transport, directory: directory.appendingPathComponent("Icons"))
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: directory) }

    private func publish(_ version: String, manifestVersion: String? = nil, icon: [String: Any]?, files: [String: Data] = [:],
                         bytes: Int? = nil) throws -> PublishedPlugin {
        let url = PluginReleaseFixture.assetURL(tag: "\(PluginReleaseFixture.pluginID.rawValue)/v\(version)")
        var manifest = PluginReleaseFixture.manifest(version: manifestVersion ?? version)
        manifest["icon"] = icon
        transport.answer(url, body: try PluginReleaseFixture.zipped(manifest, in: directory, files: files))
        return PublishedPlugin(id: PluginReleaseFixture.pluginID, releaseTitle: "Updatable", version: version,
                               packageURL: URL(string: url), packageBytes: bytes)
    }

    private func png() throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    func testDownloadsAVersionOnceAndKeepsOnlyItsIcon() throws {
        let picture = try png()
        let plugin = try publish("1.0.0", icon: ["image": "icons/app.png"], files: ["icons/app.png": picture])

        let icon = try XCTUnwrap(icons.icon(of: plugin, from: source))
        XCTAssertEqual(icon.declaration?.picture?.path, "icons/app.png")
        XCTAssertEqual(try Data(contentsOf: icon.root.appendingPathComponent("icons/app.png")), picture)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: icon.root.path)), ["icon.json", "icons"])

        let later = PublishedPluginIcons(transport: transport, directory: directory.appendingPathComponent("Icons"))
        XCTAssertEqual(try later.icon(of: plugin, from: source), icon)
        XCTAssertEqual(transport.requests.count, 1)

        // A picture the system cleared from the cache is fetched again.
        try FileManager.default.removeItem(at: icon.root.appendingPathComponent("icons/app.png"))
        XCTAssertEqual(try icons.icon(of: plugin, from: source), icon)
        XCTAssertEqual(transport.requests.count, 2)
    }

    func testANewerVersionReplacesTheKeptIcon() throws {
        let old = try XCTUnwrap(icons.icon(of: publish("1.0.0", icon: ["symbol": "link"]), from: source))
        let new = try XCTUnwrap(icons.icon(of: publish("1.1.0", icon: nil), from: source))
        XCTAssertEqual(old.declaration, .symbol("link"))
        XCTAssertNil(new.declaration, "A Plugin may declare no Plugin Icon")
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.root.path))
    }

    func testRefusesOtherRepositoriesLargePackagesAndMismatchedVersions() throws {
        let plugin = try publish("1.0.0", icon: ["symbol": "link"])
        XCTAssertNil(try icons.icon(of: plugin, from: PluginUpdateSource(github: "other/plugins")))
        let large = try publish("1.0.0", icon: ["symbol": "link"], bytes: PluginUpdateBudgets.maximumIconPackageBytes + 1)
        XCTAssertNil(try icons.icon(of: large, from: source))
        XCTAssertTrue(transport.requests.isEmpty, "Neither is asked for")
        let mislabelled = try publish("2.0.0", manifestVersion: "1.0.0", icon: ["symbol": "link"])
        XCTAssertNil(try icons.icon(of: mislabelled, from: source))
        XCTAssertEqual(transport.requests.last?.maximumResponseBytes, PluginUpdateBudgets.maximumIconPackageBytes)
    }
}
