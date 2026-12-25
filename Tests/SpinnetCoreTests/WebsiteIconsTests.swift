import AppKit
import SpinnetTestSupport
import XCTest
@testable import SpinnetCore

final class WebsiteIconsTests: XCTestCase {
    private var directory: URL!
    private var transport: RecordedGitHubTransport!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private let link = URL(string: "https://user@example.com/run?token=secret#part")!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        transport = RecordedGitHubTransport()
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func makeIcons() -> WebsiteIcons {
        WebsiteIcons(transport: transport, directory: directory, now: { [unowned self] in clock }, runInBackground: { $0() })
    }

    private func png(_ side: Int, _ color: NSColor, inset: CGFloat = 0) throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        color.setFill()
        NSRect(x: 0, y: 0, width: side, height: side).insetBy(dx: inset, dy: inset).fill()
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func color(_ tile: Data, x: Int, y: Int) throws -> NSColor {
        try XCTUnwrap(NSBitmapImageRep(data: tile)?.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
    }

    func testFetchesTheSitesIconWithoutTheConfiguredAddress() throws {
        transport.answer("https://example.com/", status: 301, headers: ["Location": "https://www.example.com/"])
        transport.answer("https://www.example.com/", body: Data(#"""
            <link rel="icon" href="/small.png" sizes="32x32"><LINK href='touch.png?a=1&amp;b=2' rel='apple-touch-icon'>
            """#.utf8))
        transport.answer("https://www.example.com/touch.png?a=1&b=2", body: try png(180, .red))
        let icons = makeIcons()
        var changes = 0
        icons.onChange = { changes += 1 }
        XCTAssertNil(icons.icon(for: link))
        icons.prepare(for: [link])

        let file = try XCTUnwrap(icons.icon(for: link))
        XCTAssertEqual(icons.icon(for: URL(string: "http://EXAMPLE.com/other")!), file, "One icon for the whole site")
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(transport.requestedURLs, ["https://example.com/", "https://www.example.com/",
                                                 "https://www.example.com/small.png", "https://www.example.com/favicon.ico",
                                                 "https://www.example.com/touch.png?a=1&b=2"])
        XCTAssertFalse(transport.requestedURLs.contains { $0.contains("secret") || $0.contains("run") || $0.contains("user") })
        let tile = try Data(contentsOf: file)
        XCTAssertGreaterThan(try color(tile, x: 128, y: 4).redComponent, 0.9, "A filled icon reaches the tile's edge")
        XCTAssertLessThan(try color(tile, x: 1, y: 1).alphaComponent, 0.1, "with rounded corners")
    }

    func testTheBrowserTabsIconComesBeforeALargerTouchIcon() throws {
        transport.answer("https://example.com/", body: Data(#"""
            <link rel="apple-touch-icon" href="/touch.png"><link rel="shortcut icon" href="/tab.ico">
            <link rel="icon" sizes="144x144" href="/tab-144.png">
            <link rel="icon" sizes="192x192" href="/dark.png" media="(prefers-color-scheme: dark)">
            """#.utf8))
        for name in ["touch.png", "tab.ico", "tab-144.png", "dark.png"] {
            transport.answer("https://example.com/\(name)", body: try png(144, name == "tab-144.png" ? .green : .red))
        }
        let icons = makeIcons()
        icons.prepare(for: [link])
        XCTAssertEqual(transport.requestedURLs, ["https://example.com/", "https://example.com/tab-144.png"])
        let tile = try Data(contentsOf: XCTUnwrap(icons.icon(for: link)))
        XCTAssertLessThan(try color(tile, x: 128, y: 128).redComponent, 0.5)
    }

    func testKeepsAnIconRefreshesItWhenDueAndForgetsUnusedSites() throws {
        transport.answer("https://example.com/favicon.ico", body: try png(32, .black))
        makeIcons().prepare(for: [link])
        let sent = transport.requests.count
        let icons = makeIcons()
        let first = try XCTUnwrap(icons.icon(for: link), "Kept between launches")
        icons.prepare(for: [link])
        XCTAssertEqual(transport.requests.count, sent)

        clock += WebsiteIconBudgets.refreshInterval + 1
        transport.answer("https://example.com/favicon.ico", body: try png(32, .blue))
        icons.prepare(for: [link])
        let second = try XCTUnwrap(icons.icon(for: link))
        XCTAssertNotEqual(first, second, "A changed icon is another file")
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))

        icons.prepare(for: [])
        XCTAssertNil(icons.icon(for: link))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
    }

    func testASiteWithoutAnIconIsLeftAloneForAWhile() {
        let icons = makeIcons()
        icons.prepare(for: [link])
        let sent = transport.requests.count
        XCTAssertGreaterThan(sent, 0)
        icons.prepare(for: [link])
        XCTAssertEqual(transport.requests.count, sent)
        clock += WebsiteIconBudgets.retryInterval + 1
        icons.prepare(for: [link])
        XCTAssertGreaterThan(transport.requests.count, sent)
        XCTAssertNil(icons.icon(for: link))
    }

    func testLocalHostsAreNeverAskedEvenThroughAPublicPage() throws {
        let icons = makeIcons()
        icons.prepare(for: ["http://localhost:3000", "http://192.168.1.1/admin", "http://printer/", "http://nas.local/", "http://[::1]/"]
            .map { URL(string: $0)! })
        XCTAssertEqual(transport.requests.count, 0)

        transport.answer("https://example.com/", body: Data(#"<link rel="icon" sizes="96x96" href="http://192.168.1.1/reboot">"#.utf8))
        transport.answer("https://example.com/apple-touch-icon.png", status: 302, headers: ["Location": "https://10.0.0.1/x"])
        icons.prepare(for: [link])
        XCTAssertTrue(transport.requests.allSatisfy { $0.url.host == "example.com" && $0.url.scheme == "https" })
    }

    func testASmallOrTransparentIconLiesOnAWhiteTile() throws {
        for (data, name) in [(try png(32, .black), "small"), (try png(128, .black, inset: 20), "transparent")] {
            let tile = try XCTUnwrap(WebsiteIcons.tile(from: data), name)
            XCTAssertGreaterThan(try color(tile, x: 128, y: 14).redComponent, 0.95, name)
            XCTAssertLessThan(try color(tile, x: 128, y: 128).redComponent, 0.1, name)
        }
        XCTAssertNil(WebsiteIcons.tile(from: Data("<svg/>".utf8)))
        XCTAssertNil(WebsiteIcons.tile(from: try png(64, .clear)), "Nothing to see")
    }

    // MARK: Titles

    func testKeepsTheFrontPagesTitleWithoutAskingForTheConfiguredAddress() throws {
        let page = Data(#"<head><title>Example Inc. | Home</title></head>"#.utf8)
        transport.answer("https://example.com/", status: 301, headers: ["Location": "https://www.example.com/"])
        transport.answer("https://www.example.com/", body: page)
        let icons = makeIcons()
        var changes = 0
        icons.onChange = { changes += 1 }
        XCTAssertNil(icons.title(for: link))
        icons.prepare(for: [link])
        XCTAssertEqual(icons.title(for: link), "Example Inc.")
        XCTAssertNil(icons.icon(for: link), "A title needs no icon")
        XCTAssertEqual(changes, 1)
        XCTAssertFalse(transport.requestedURLs.contains { $0.contains("secret") || $0.contains("run") || $0.contains("user") })
        XCTAssertEqual(transport.requestedURLs.filter { $0.hasSuffix(".com/") }.count, 2, "One request serves both")
        XCTAssertEqual(makeIcons().title(for: link), "Example Inc.", "Kept between launches")

        clock += WebsiteIconBudgets.retryInterval + 1
        transport.answer("https://www.example.com/", status: 503)
        icons.prepare(for: [link])
        XCTAssertEqual(icons.title(for: link), "Example Inc.", "A page that does not answer changes nothing")
        XCTAssertEqual(changes, 1)

        icons.prepare(for: [])
        XCTAssertNil(icons.title(for: link))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
    }

    /// Icons kept by a Host that kept no titles.
    func testAKeptIconWithoutATitleIsAskedForAgain() throws {
        transport.answer("https://example.com/favicon.ico", body: try png(32, .black))
        makeIcons().prepare(for: [link])
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where file.pathExtension == "txt" { try FileManager.default.removeItem(at: file) }
        let icons = makeIcons()
        XCTAssertNotNil(icons.icon(for: link))
        XCTAssertNil(icons.title(for: link))
        transport.answer("https://example.com/", body: Data("<title>Example</title>".utf8))
        icons.prepare(for: [link])
        XCTAssertEqual(icons.title(for: link), "Example")

        // A page without a title is not asked again before its icon is due.
        transport.answer("https://example.com/", body: Data("<p>".utf8))
        clock += WebsiteIconBudgets.refreshInterval + 1
        icons.prepare(for: [link])
        XCTAssertNil(icons.title(for: link))
        let sent = transport.requests.count
        makeIcons().prepare(for: [link])
        XCTAssertEqual(transport.requests.count, sent)
    }

    func testAFrontPageThatLeadsToAnotherSiteGivesNoTitle() {
        transport.answer("https://example.com/", status: 302, headers: ["Location": "https://accounts.example.org/"])
        transport.answer("https://accounts.example.org/", body: Data("<title>Sign In</title>".utf8))
        let icons = makeIcons()
        icons.prepare(for: [link])
        XCTAssertNil(icons.title(for: link))

        // Another subdomain may be a gate of the site too, unless it says otherwise.
        let site = URL(string: "https://example.com/")!, gate = URL(string: "https://passport.example.com/visitor")!
        XCTAssertNil(WebsiteIcons.title(in: "<title>Visitor System</title>", at: gate, of: site))
        XCTAssertEqual(WebsiteIcons.title(in: #"<meta property="og:site_name" content="Example">"#, at: gate, of: site), "Example")
    }

    func testASiteGoesByTheNameItDeclaresElseThePartOfItsTitleThatNamesIt() {
        let site = URL(string: "https://www.example.com/")!
        for (html, title) in [
            (#"<title>Austrian Economics | Example</title><meta content='Mises Institute' property="og:site_name">"#, "Mises Institute"),
            (#"<meta name="application-name" content="Tom &amp; Jerry&#39;s &#x4F60;"><title>x</title>"#, "Tom & Jerry's 你"),
            (#"<meta name="description" content="a > b"><meta property="og:site_name" content="A > B">"#, "A > B"),
            ("<TITLE lang=en>\n  Home -\n Example News </TITLE>", "Example News"),
            ("<title>Breaking News, World News - Example</title>", "Example"),
            ("<title>首页 | 示例网</title>", "示例网"),
            ("<title>Half-hour well-being</title>", "Half-hour well-being"),
            ("<title>Example: The canvas</title>", "Example"), ("<title>Mission: Impossible</title>", "Mission: Impossible"),
            ("<title>Example Home | Breaking News</title>", "Example"), ("<title>Sweet Home</title>", "Sweet Home"),
            ("<title>示例(EX.COM)-正品低价</title>", "示例(EX.COM)"), ("<title>验证码_示例网</title>", "示例网"),
            (#"<meta property="og:site_name" content="示例 - 高品质指南">"#, "示例"),
            ("<title>A\u{202E}B\u{0007}</title>", "AB"),
            ("<title>\(String(repeating: "a", count: 90))</title>", String(repeating: "a", count: 59) + "…"),
            ("<title>Home</title>", nil), ("<title> </title>", nil), ("<title>\u{FFFD}\u{FFFD}</title>", nil), ("<p>None</p>", nil)
        ] as [(String, String?)] {
            XCTAssertEqual(WebsiteIcons.title(in: html, at: site, of: site), title, html)
        }
    }
}
