import SpinnetTestSupport
import XCTest

/// The architecture guard (#49): the Host's modules under `Sources/` do not
/// name the Plugin IDs, Command IDs or External App bundle IDs that the
/// official Plugin fixtures declare. Plugin behaviour belongs in the Plugin
/// (ADR 0009).
///
/// Every occurrence the Host still has is listed below, per file and literal,
/// with the reason it may stay or the W ticket under #47 that removes it. The
/// Plugin-behaviour exceptions may only shrink: a new occurrence fails, and
/// so does an exception that no longer matches what it excuses. Adding an
/// official Plugin uses the same generic services. The Clipboard History window, the
/// one Host Surface, needs none: the Host presents it for whichever Plugin
/// asks and names no Plugin to do so.
final class ArchitectureGuardTests: XCTestCase {
    private static let repository = TestRepository.root

    static let exceptions: [ArchitectureGuard.Exception] = [
        // Window Position's Command ID is also the catalogue ID of the Host
        // Service any Plugin may name (ADR 0020).
        .init("Sources/SpinnetCore/Services/HostServiceCatalogue.swift", "window.restore", count: 2, .catalogueID),

        // Apps the test kit offers a Plugin's tests as the App in front.
        .init("Sources/SpinnetPluginTestKit/RecordedApps.swift", "com.apple.Safari", .testFixture),
        .init("Sources/SpinnetPluginTestKit/RecordedApps.swift", "com.apple.finder", .testFixture),

        // The retired Screenshot Plugin's Menu Items move onto
        // another Plugin, which no manifest's `migrations` can declare.
        .init("Sources/SpinnetHost/Application/Migrations/ScreenshotPluginMigration.swift", "com.spinnet.builtin.screenshot", .retiredPluginMigration),
        .init("Sources/SpinnetHost/Application/Migrations/ScreenshotPluginMigration.swift", "builtin.capture_area", .retiredPluginMigration),
        .init("Sources/SpinnetHost/Application/Migrations/ScreenshotPluginMigration.swift", "builtin.capture_full_screen", .retiredPluginMigration),
        .init("Sources/SpinnetHost/Application/Migrations/ScreenshotPluginMigration.swift", "builtin.capture_window", .retiredPluginMigration)
    ] + officialPluginList

    /// The Welcome Guide's fixed list names each Official Plugin's identity
    /// once, and nothing else of it. An official Plugin missing from the list
    /// fails too, as an exception that no longer matches.
    private static var officialPluginList: [ArchitectureGuard.Exception] {
        let packages = (try? OfficialPluginFixtures.all()) ?? []
        return packages.map {
            .init("Sources/SpinnetHost/Settings/OfficialPlugins.swift", $0.manifest.id.rawValue, .officialPluginList)
        }
    }

    func testHostModulesNameNoPluginSpecificLiteralsBeyondTheExceptions() throws {
        try XCTSkipIf(SlowTests.skipped, SlowTests.reason)
        let declared = try declaredLiterals()
        let sources = try hostSources()
        XCTAssertGreaterThanOrEqual(Set(declared.map(\.pluginID)).count, 6, "the manifests were not found")
        XCTAssertFalse(sources.isEmpty, "the Host's sources were not found")

        for violation in ArchitectureGuard.violations(declared: declared, sources: sources,
                                                      exceptions: Self.exceptions) {
            XCTFail(violation)
        }
    }

    func testScriptedAppBundleIDsDoNotAppearInServicesOrRuntime() throws {
        let fixtureApps = try OfficialPluginFixtures.all().flatMap { $0.manifest.appScripts.map(\.bundleID) }
        let scriptedApps = Set(fixtureApps + ["com.spotify.client", "com.hezongyidev.bob", "com.apple.finder",
                            "com.google.chrome", "com.apple.safari", "com.apple.music", "com.apple.terminal", "com.apple.systemevents"])
        let sources = try hostSources().filter { path, _ in
            path.contains("/Services/") || path.contains("/Runtime/")
        }
        let declared = scriptedApps.map {
            ArchitectureGuard.DeclaredLiteral(text: $0, kind: .externalAppBundleID, pluginID: $0)
        }
        let refusals = ["com.apple.systemevents", "com.apple.terminal"].map {
            ArchitectureGuard.Exception("Sources/SpinnetCore/Services/RefusedApps.swift", $0, .refusedApp)
        }
        XCTAssertEqual(ArchitectureGuard.violations(declared: declared, sources: sources, exceptions: refusals), [])
    }

    /// Plugin behaviour lives outside the Host: every exception stays for a
    /// documented reason, and none waits for a ticket to remove it.
    func testNoExceptionIsLeftToMigrate() {
        for exception in Self.exceptions {
            if case .removedBy(let ticket) = exception.reason {
                XCTFail("\(exception.file) still names \"\(exception.literal)\" until \(ticket)")
            }
        }
    }

    /// The literals come from the frozen official Plugin fixtures, not the
    /// live SpinnetPlugins packages: refresh `Tests/Fixtures/OfficialPlugins`
    /// whenever SpinnetPlugins' pins move, or the guard checks stale manifests.
    private func declaredLiterals() throws -> [ArchitectureGuard.DeclaredLiteral] {
        try OfficialPluginFixtures.all().flatMap { package in
            try ArchitectureGuard.declaredLiterals(inManifest: Data(contentsOf:
                package.rootURL.appendingPathComponent("manifest.json")))
        }
    }

    /// Every Swift file under `Sources/`, keyed by its path from the
    /// repository root.
    /// A child can exit between any two writes, and SIGPIPE would end the Host.
    func testEveryPipeAChildReadsThrowsWhenBroken() throws {
        let assignment = try NSRegularExpression(pattern: #"\.standardInput = (\w+)\s*$"#, options: .anchorsMatchLines)
        for (path, source) in try hostSources() {
            let range = NSRange(source.startIndex..., in: source)
            for match in assignment.matches(in: source, range: range) {
                let name = String(source[Range(match.range(at: 1), in: source)!])
                XCTAssertNotNil(source.range(of: "let \(name) = .*throwingOnBrokenPipe\\(\\)", options: .regularExpression),
                                "\(path): create \(name) with Pipe().throwingOnBrokenPipe()")
            }
        }
    }

    private func hostSources() throws -> [String: String] {
        let root = Self.repository.appendingPathComponent("Sources").standardizedFileURL
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        var sources: [String: String] = [:]
        for file in files {
            let relative = String(file.standardizedFileURL.path.dropFirst(root.path.count + 1))
            sources["Sources/" + relative] = try String(contentsOf: file, encoding: .utf8)
        }
        return sources
    }
}

/// The scanner behind the architecture guard, run against source trees held
/// in memory.
final class ArchitectureGuardScannerTests: XCTestCase {
    private let bob = [
        ArchitectureGuard.DeclaredLiteral(text: "com.spinnet.bob", kind: .pluginID, pluginID: "com.spinnet.bob")
    ]

    func testPluginIDInAGeneralHostModuleIsReported() {
        let violations = ArchitectureGuard.violations(
            declared: bob,
            sources: ["Sources/SpinnetCore/Broker.swift": #"let bob = PluginID("com.spinnet.bob")"#],
            exceptions: []
        )

        XCTAssertEqual(violations, [
            #"Sources/SpinnetCore/Broker.swift names "com.spinnet.bob", the Plugin ID of com.spinnet.bob, 1 time "#
                + "where its exceptions allow 0. Keep Plugin behaviour in the Plugin rather than in a general "
                + "Host module (ADR 0009)."
        ])
    }

    func testExceptionCoversExactlyItsCountInItsFile() {
        let exception = ArchitectureGuard.Exception(
            "Sources/SpinnetCore/Broker.swift", "com.spinnet.bob", count: 1, .removedBy("W8 #55")
        )
        let once = #"let bob = PluginID("com.spinnet.bob")"#
        let twice = once + "\n" + #"let again = PluginID("com.spinnet.bob")"#

        XCTAssertEqual(ArchitectureGuard.violations(
            declared: bob, sources: ["Sources/SpinnetCore/Broker.swift": once], exceptions: [exception]
        ), [])
        XCTAssertEqual(ArchitectureGuard.violations(
            declared: bob, sources: ["Sources/SpinnetCore/Broker.swift": twice], exceptions: [exception]
        ).count, 1, "a new occurrence in an excepted file must fail")
        XCTAssertEqual(ArchitectureGuard.violations(
            declared: bob,
            sources: ["Sources/SpinnetCore/Broker.swift": once, "Sources/SpinnetHost/Other.swift": once],
            exceptions: [exception]
        ).count, 1, "an exception covers only its own file")
    }

    func testExceptionThatNoLongerMatchesIsReportedAsStale() {
        let exception = ArchitectureGuard.Exception(
            "Sources/SpinnetCore/Broker.swift", "com.spinnet.bob", count: 2, .removedBy("W8 #55")
        )
        let once = #"let bob = PluginID("com.spinnet.bob")"#

        let fewer = ArchitectureGuard.violations(
            declared: bob, sources: ["Sources/SpinnetCore/Broker.swift": once], exceptions: [exception]
        )
        let gone = ArchitectureGuard.violations(declared: bob, sources: [:], exceptions: [exception])

        XCTAssertEqual(fewer, [
            #"The exception for "com.spinnet.bob" in Sources/SpinnetCore/Broker.swift (removed by W8 #55) "#
                + "allows 2 but finds 1. The list may only shrink: lower its count to 1."
        ])
        XCTAssertEqual(gone, [
            #"The exception for "com.spinnet.bob" in Sources/SpinnetCore/Broker.swift (removed by W8 #55) "#
                + "allows 2 but finds 0. The list may only shrink: delete it."
        ])
    }

    func testFileAndLiteralTakeOneException() {
        let exception = ArchitectureGuard.Exception(
            "Sources/SpinnetCore/Broker.swift", "com.spinnet.bob", .removedBy("W8 #55")
        )

        XCTAssertEqual(ArchitectureGuard.violations(
            declared: bob,
            sources: ["Sources/SpinnetCore/Broker.swift": #"let bob = PluginID("com.spinnet.bob")"#],
            exceptions: [exception, exception]
        ), [#"The exception for "com.spinnet.bob" in Sources/SpinnetCore/Broker.swift is listed 2 times; "#
            + "keep one and give it the count."])
    }

    func testManifestDeclaresItsPluginCommandAndExternalAppIDs() throws {
        let manifest = Data(#"""
        {
          "engines":{"spinnet":"^1.0.0"},
          "id": "com.example.bob",
          "future_field": {"anything": true},
          "capability_scopes": [
            {"capability": "read_selected_text", "external_apps": []},
            {"capability": "control_external_app", "external_apps": [{"bundle_id": "com.example.Bob"}]}
          ],
          "commands": [{"id": "bob.translate"}, {"id": "bob.capture"}]
        }
        """#.utf8)

        let declared = try ArchitectureGuard.declaredLiterals(inManifest: manifest)

        XCTAssertEqual(declared.map(\.text), ["com.example.bob", "bob.translate", "bob.capture", "com.example.Bob"])
        XCTAssertEqual(declared.map(\.kind), [.pluginID, .commandID, .commandID, .externalAppBundleID])
        XCTAssertEqual(Set(declared.map(\.pluginID)), ["com.example.bob"])
        XCTAssertEqual(try ArchitectureGuard.declaredLiterals(inManifest: Data(#"{"id": "com.example.bare"}"#.utf8))
            .map(\.text), ["com.example.bare"])
    }

    func testOnlyWholeLiteralsInStringLiteralsCount() {
        let center = [
            ArchitectureGuard.DeclaredLiteral(text: "window.center", kind: .commandID,
                                              pluginID: "com.spinnet.window-position")
        ]
        func count(_ source: String) -> Int {
            ArchitectureGuard.violations(declared: center, sources: ["Sources/SpinnetHost/A.swift": source],
                                         exceptions: []).count
        }

        XCTAssertEqual(count("window.center()"), 0, "member access is not a Command ID")
        XCTAssertEqual(count(#"// Runs "window.center" when chosen"#), 0)
        XCTAssertEqual(count(#"/* "window.center" /* nested */ "window.center" */ let a = 1"#), 0)
        XCTAssertEqual(count(#"let queue = "window.center-queue""#), 0)
        XCTAssertEqual(count(#"let other = "window.center_third""#), 0)
        XCTAssertEqual(count(#"let other = "app.window.center""#), 0)

        XCTAssertEqual(count(#"let id = "window.center""#), 1)
        XCTAssertEqual(count(#"let id = "Run window.center." + "#), 1)
        XCTAssertEqual(count(#"let id = "WINDOW.CENTER""#), 1, "IDs differing only in case still name the Command")
        XCTAssertEqual(count(##"let id = #"window.center"#"##), 1)
        XCTAssertEqual(count("let id = \"\"\"\n    window.center\n    \"\"\""), 1)
        XCTAssertEqual(count(#"let id = "\(prefix)window.center""#), 1)
        XCTAssertEqual(count(#"let id = "\(flag ? "window.center" : "other")""#), 1)
        XCTAssertEqual(count(#"let a = "\"", b = "window.center""#), 1, "an escaped quote does not end a literal")
    }
}
