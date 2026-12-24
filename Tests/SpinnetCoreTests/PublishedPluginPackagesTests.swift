import AppKit
import SpinnetTestSupport
import XCTest
@testable import SpinnetCore

final class PublishedPluginPackagesTests: XCTestCase {
    private var directory: URL!
    private var transport: RecordedGitHubTransport!
    private var packages: PublishedPluginPackages!
    private var source: PluginUpdateSource { try! PluginUpdateSource(github: PluginReleaseFixture.repository) }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        transport = RecordedGitHubTransport()
        packages = PublishedPluginPackages(transport: transport, directory: directory.appendingPathComponent("Packages"))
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

    func testDownloadsAVersionOnceAndKeepsItsPackage() throws {
        let picture = try png()
        let plugin = try publish("1.0.0", icon: ["image": "icons/app.png"], files: ["icons/app.png": picture])

        let package = try XCTUnwrap(packages.package(of: plugin, from: source))
        XCTAssertEqual(package.manifest.icon?.picture?.path, "icons/app.png")
        XCTAssertFalse(package.manifest.commands.isEmpty, "Its details list what it does")
        XCTAssertEqual(try Data(contentsOf: package.rootURL.appendingPathComponent("icons/app.png")), picture)

        let later = PublishedPluginPackages(transport: transport, directory: directory.appendingPathComponent("Packages"))
        XCTAssertEqual(try later.package(of: plugin, from: source)?.manifest, package.manifest)
        XCTAssertEqual(transport.requests.count, 1)

        // A picture the system cleared from the cache is fetched again.
        try FileManager.default.removeItem(at: package.rootURL.appendingPathComponent("icons/app.png"))
        XCTAssertEqual(try packages.package(of: plugin, from: source)?.manifest, package.manifest)
        XCTAssertEqual(transport.requests.count, 2)
    }

    func testANewerVersionReplacesTheKeptPackage() throws {
        let old = try XCTUnwrap(packages.package(of: publish("1.0.0", icon: ["symbol": "link"]), from: source))
        let new = try XCTUnwrap(packages.package(of: publish("1.1.0", icon: nil), from: source))
        XCTAssertEqual(old.manifest.icon, .symbol("link"))
        XCTAssertNil(new.manifest.icon, "A Plugin may declare no Plugin Icon")
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.rootURL.path))
    }

    func testRefusesOtherRepositoriesLargePackagesAndMismatchedVersions() throws {
        let plugin = try publish("1.0.0", icon: ["symbol": "link"])
        XCTAssertNil(try packages.package(of: plugin, from: PluginUpdateSource(github: "other/plugins")))
        let large = try publish("1.0.0", icon: ["symbol": "link"], bytes: PluginUpdateBudgets.maximumListedPackageBytes + 1)
        XCTAssertNil(try packages.package(of: large, from: source))
        XCTAssertTrue(transport.requests.isEmpty, "Neither is asked for")
        let mislabelled = try publish("2.0.0", manifestVersion: "1.0.0", icon: ["symbol": "link"])
        XCTAssertNil(try packages.package(of: mislabelled, from: source))
        XCTAssertEqual(transport.requests.last?.maximumResponseBytes, PluginUpdateBudgets.maximumListedPackageBytes)
    }
}
