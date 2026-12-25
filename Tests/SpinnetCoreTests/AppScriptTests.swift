import XCTest
import SpinnetCore
import SpinnetPluginTestKit
import SpinnetTestSupport

final class AppScriptTests: XCTestCase {
    private let id = CommandID("control")
    private let target = "com.example.editor"

    private func manifest(scripts: [AppScriptDeclaration]? = nil,
                          apps: [PluginCapabilityScope.ExternalAppScope]? = nil) throws -> PluginManifest {
        try PluginManifest(appScripts: scripts ?? [.init(id: "edit", file: "edit.applescript", bundleID: target, commandIDs: [id])],
                           id: .init("test.app-script"), name: "Script", version: "1.0.0",
                           capabilities: [.controlExternalApp],
                           capabilityScopes: [.init(capability: .controlExternalApp, commandIDs: [id, .init("other")],
                                                    externalApps: apps ?? [.init(bundleID: target, name: "Editor", scripting: true)])],
                           commands: [.init(id: id, title: "Control", execution: .javascript, scriptPath: "main.js"),
                                      .init(id: .init("other"), title: "Other", execution: .javascript, scriptPath: "main.js")])
    }

    private var input: JSONValue { .object(["script": .string("edit"), "handler": .string("handler"), "arguments": .array([.null, .bool(true), .number(42)])]) }

    func testRefusedAppsMatchTheSchemaAndReferenceIgnoringCase() throws {
        let api = TestRepository.root.appendingPathComponent("PluginAPI")
        let data = try Data(contentsOf: api.appendingPathComponent("schemas/manifest.schema.json"))
        let schema = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let definitions = try XCTUnwrap(schema["$defs"] as? [String: Any])
        let refused = try XCTUnwrap(definitions["refusedApp"] as? [String: Any])
        let ids = try XCTUnwrap(refused["enum"] as? [String])
        let reference = try String(contentsOf: api.appendingPathComponent("reference/app-scripts.md"), encoding: .utf8)
        let section = try XCTUnwrap(reference.components(separatedBy: "## Apps a Plugin cannot control").last)
        let documented = section.components(separatedBy: "\n").filter { $0.hasPrefix("| ") }
            .flatMap { $0.components(separatedBy: "`").enumerated().compactMap { $0.offset.isMultiple(of: 2) ? nil : $0.element } }
        let expected = RefusedApps.bundleIDs.map { $0.lowercased() }
        XCTAssertEqual(ids.map { $0.lowercased() }, expected)
        XCTAssertEqual(documented.map { $0.lowercased() }, expected)
        XCTAssertEqual(Set(expected).count, expected.count)
        for id in expected {
            XCTAssertTrue(RefusedApps.contains(id.uppercased()), id)
        }
        if let own = Bundle.main.bundleIdentifier {
            XCTAssertTrue(RefusedApps.contains(own))
            XCTAssertTrue(RefusedApps.contains(own.uppercased()))
        }
        XCTAssertFalse(RefusedApps.contains(target))
    }

    func testLoaderRefusesScriptsAndLinksIntoEveryRefusedAppIgnoringCase() throws {
        let script = try JSONEncoder().encode(manifest())
        let link = try JSONEncoder().encode(DeepLinkTemplateTests.manifest())
        for (data, allowed) in [(script, target), (link, "com.example.notes")] {
            XCTAssertNoThrow(try PluginManifestLoader.decode(data))
            let json = String(decoding: data, as: UTF8.self)
            for app in RefusedApps.bundleIDs {
                for id in [app.lowercased(), app.uppercased()] {
                    let changed = json.replacingOccurrences(of: allowed, with: id)
                    XCTAssertThrowsError(try PluginManifestLoader.decode(Data(changed.utf8)), id)
                }
            }
        }
    }

    func testManifestRefusesInvalidDeclarationsAndRetiredScope() throws {
        for app in [
            PluginCapabilityScope.ExternalAppScope(bundleID: target, name: "Editor"),
            .init(bundleID: "COM.APPLE.SYSTEMEVENTS", name: "Events", scripting: true),
            .init(bundleID: target, scripting: true),
            .init(bundleID: "com.example.\"evil", name: "Editor", scripting: true)
        ] { XCTAssertThrowsError(try manifest(apps: [app])) }
        XCTAssertThrowsError(try manifest(apps: [
            .init(bundleID: target, name: "Editor", scripting: true),
            .init(bundleID: target.uppercased(), name: "Editor", scripting: true)
        ]))
        for path in ["../edit.applescript", "/edit.applescript", "sub/../edit.applescript", "edit.scpt"] {
            XCTAssertThrowsError(try manifest(scripts: [.init(id: "edit", file: path, bundleID: target)]))
        }
        XCTAssertThrowsError(try manifest(scripts: [
            .init(id: "edit", file: "edit.applescript", bundleID: target, launchesApp: true),
            .init(id: "second", file: "edit.applescript", bundleID: target)
        ]))
        for name in ["bob", "spotify"] {
            let path = TestRepository.tests.appendingPathComponent("Fixtures/HostPlugins/retired-\(name)-manifest.json")
            XCTAssertThrowsError(try PluginManifestLoader.decode(Data(contentsOf: path))) {
                XCTAssertEqual($0 as? ConfigurationError, AppScriptDeclaration.retiredScopeRefusal)
            }
        }
    }

    func testScopeAndTypedCallLimits() throws {
        let manifest = try manifest()
        XCTAssertEqual(try AppScriptCall(input, manifest: manifest, commandID: id).arguments, [.null, .bool(true), .number(42)])
        XCTAssertThrowsError(try AppScriptCall(input, manifest: manifest, commandID: .init("other")))
        XCTAssertThrowsError(try AppScriptCall(.object(["script": .string("edit"), "handler": .string("a()")]), manifest: manifest, commandID: id))
        XCTAssertThrowsError(try AppScriptCall(.object(["script": .string("edit"), "handler": .string("handler"), "arguments": .array(Array(repeating: .null, count: 17))]), manifest: manifest, commandID: id))
        let quoted = String(repeating: "\"", count: 128 * 1024)
        XCTAssertNoThrow(try AppScriptCall(.object(["script": .string("edit"), "handler": .string("handler"), "arguments": .array([.string(quoted)])]), manifest: manifest, commandID: id))
    }

    func testSourceIsBoundAtAdmissionAndSymlinksAreRefused() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(manifest()).write(to: directory.appendingPathComponent("manifest.json"))
        let file = directory.appendingPathComponent("edit.applescript")
        try Data("on handler()\nreturn 42\nend handler".utf8).write(to: file)
        let package = try PluginManifestLoader.load(packageAt: directory)
        try Data(repeating: 65, count: 65537).write(to: file)
        XCTAssertTrue(package.appScriptSources["edit"]!.contains("42"))
        XCTAssertThrowsError(try PluginManifestLoader.load(packageAt: directory))
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: directory.appendingPathComponent("manifest.json"))
        XCTAssertThrowsError(try PluginManifestLoader.load(packageAt: directory))
    }

    func testPreparationUsesGrantedCommandsAndRechecksFrontApp() throws {
        let manifest = try manifest()
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/app-script-fixture"), manifest: manifest)
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(package)
        let action = try ActionConfiguration(id: .init("action"), pluginID: manifest.id, command: manifest.commands[0], input: .null)
        var calls: [String] = []
        var front = "front"
        let broker = CapabilityCheckedHostServiceBroker(grantStore: grants, systemPermissionCheck: { _ in true },
            externalApps: .init(appScripts: .init(prepare: { bundle, launches, _, check in
                try check()
                calls.append(bundle)
                XCTAssertFalse(launches)
                front = "another"
                return true
            }, frontApp: { front })), pluginRegistry: registry)
        let control = ActionExecutionControl()
        XCTAssertThrowsError(try broker.prepareAppScripts(for: package, action: action, control: control)) {
            XCTAssertEqual($0 as? PluginHostServiceError, .capabilityDenied(.controlExternalApp))
        }
        XCTAssertEqual(calls, [])
        grants.agree(to: manifest)
        let preparation = try broker.prepareAppScripts(for: package, action: action, control: control)
        defer { preparation.end() }
        XCTAssertThrowsError(try preparation.check())
        XCTAssertEqual(calls, [target])
    }

    func testAMissingAppIsNamedAsTheManifestNamesIt() throws {
        let manifest = try manifest()
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/app-script-fixture"), manifest: manifest)
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(package)
        grants.agree(to: manifest)
        let broker = CapabilityCheckedHostServiceBroker(grantStore: grants, systemPermissionCheck: { _ in true },
            externalApps: .init(appScripts: .init(prepare: { bundle, _, _, _ in throw PluginHostServiceError.externalAppMissing(bundle) })),
            pluginRegistry: registry)
        let action = try ActionConfiguration(id: .init("action"), pluginID: manifest.id, command: manifest.commands[0], input: .null)
        let name = try XCTUnwrap(manifest.scope(for: .controlExternalApp)?.externalApps.first?.name)
        XCTAssertThrowsError(try broker.prepareAppScripts(for: package, action: action, control: .init())) {
            XCTAssertEqual($0 as? PluginHostServiceError, .externalAppMissing("Install \(name) to use \(name) Commands"))
        }
    }

    func testRecordedScriptErrorsAreCatchableWithTheirNumber() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(manifest()).write(to: directory.appendingPathComponent("manifest.json"))
        try Data("on handler()\nreturn 42\nend handler".utf8).write(to: directory.appendingPathComponent("edit.applescript"))
        try Data("""
        (() => { try { return spinnet.apps.runScript({script: "edit", handler: "handler"}); }
        catch (e) { return {code: e.code, number: e.number || null, message: e.message}; } })()
        """.utf8).write(to: directory.appendingPathComponent("main.js"))
        let plugin = try PluginUnderTest(packageAt: directory)
        let helper = try PluginTestHelper()
        defer { helper.shutdown() }
        for error in [PluginHostServiceError.appScriptFailed(number: 123, message: "No window"),
                      .appScriptAvailability(.notRunning), .appScriptAvailability(.permissionNeeded)] {
            let run = helper.run(PluginTestInvocation("control"), of: plugin, answering: RecordedHostServices(operations: ["apps.runScript": .failure(error)]))
            let result = try run.result.get()
            XCTAssertEqual(result.value(atPointer: "/code"), .string(error.runtimeFailureCategory.rawValue))
            if case .appScriptFailed = error { XCTAssertEqual(result.value(atPointer: "/number"), .number(123)) }
        }
    }
}

extension AppScriptTests {
    func testRevocationKillsRunnerBeforeReplacementCanStart() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let manifest = try manifest()
        try JSONEncoder().encode(manifest).write(to: directory.appendingPathComponent("manifest.json"))
        try Data("on handler()\nreturn 42\nend handler".utf8).write(to: directory.appendingPathComponent("edit.applescript"))
        try Data("spinnet.apps.runScript({script:'edit', handler:'handler'})".utf8).write(to: directory.appendingPathComponent("main.js"))
        let package = try PluginManifestLoader.load(packageAt: directory)
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(package)
        grants.agree(to: manifest)
        let supervisor = PluginRuntimeSupervisor(helperURL: try XCTUnwrap(PluginTestHelper.locate()), registry: registry, grantStore: grants)
        defer { supervisor.shutdown() }
        let started = DispatchSemaphore(value: 0), finished = DispatchSemaphore(value: 0)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["20"]
        let broker = CapabilityCheckedHostServiceBroker(grantStore: grants, systemPermissionCheck: { _ in true },
            externalApps: .init(appScripts: .init(run: { _, _, control in
                try control.startRunner(start: { try process.run() }, terminate: {
                    if process.isRunning { process.terminate() }
                    while process.isRunning { Thread.sleep(forTimeInterval: 0.001) }
                })
                defer { control.clearRunnerTermination() }
                started.signal()
                while process.isRunning { Thread.sleep(forTimeInterval: 0.005) }
                try control.check()
                return .null
            })), pluginRegistry: registry)
        let action = try ActionConfiguration(id: .init("action"), pluginID: manifest.id, command: manifest.commands[0], input: .null)
        DispatchQueue.global().async {
            defer { finished.signal() }
            do { _ = try supervisor.execute(action, in: package, using: broker); XCTFail("Revocation must end the invocation") } catch {}
        }
        XCTAssertEqual(started.wait(timeout: .now() + 3), .success)
        grants.removeConsent(for: manifest.id)
        XCTAssertFalse(process.isRunning)
        XCTAssertEqual(finished.wait(timeout: .now() + 2), .success)
    }
}

extension AppScriptTests {
    func testTargetedURLOpenPreservesApplicationAndNeverFallsBack() throws {
        let command = CommandDeclaration(id: .init("open"), title: "Open",
                                         execution: .javascript, scriptPath: "main.js")
        let manifest = try PluginManifest(id: .init("test.open-url"), name: "Links", version: "1.0.0",
                                          capabilities: [.openURL], commands: [command])
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/open-url-fixture"), manifest: manifest)
        let action = try ActionConfiguration(id: .init("open"), pluginID: manifest.id, command: command, input: .null)
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        var openedDefault = false
        var chosen: String?
        let broker = CapabilityCheckedHostServiceBroker(grantStore: grants, systemPermissionCheck: { _ in true },
            workspace: .init(urlOpener: { _ in openedDefault = true }, targetedURLOpener: { _, application in
                chosen = application
                throw PluginHostServiceError.failed("The App refused the link")
            }))
        let input: JSONValue = .object(["url": .string("https://example.com"), "application": .string("com.example.browser")])
        let call = PluginRuntimeHostServiceCall(invocationID: "open", actionID: action.id, requestID: "1", name: "open.url", input: input)
        let resolved = try PluginInterfaceContracts.host.resolve(call, declaredBy: manifest).get()
        XCTAssertEqual(resolved.input, input)
        XCTAssertThrowsError(try broker.execute(request: resolved, for: package, action: action))
        XCTAssertEqual(chosen, "com.example.browser")
        XCTAssertFalse(openedDefault)
        XCTAssertThrowsError(try OpenURLInput(.object(["url": .string("file:///tmp/fixture"), "application": .string("com.example.browser")])))
    }

    /// `open.path` may name its App. One that cannot be opened is never
    /// replaced by another.
    func testTargetedPathOpenPreservesApplicationAndNeverFallsBack() throws {
        let command = CommandDeclaration(id: .init("open"), title: "Open", execution: .javascript, scriptPath: "main.js")
        let manifest = try PluginManifest(id: .init("test.open-path"), name: "Paths", version: "1.0.0",
                                          capabilities: [.openLocalPath], commands: [command])
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/open-path-fixture"), manifest: manifest)
        let action = try ActionConfiguration(id: .init("open"), pluginID: manifest.id, command: command, input: .null)
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        var openedDefault: [String] = [], chosen: [String] = []
        let broker = CapabilityCheckedHostServiceBroker(grantStore: grants, systemPermissionCheck: { _ in true },
            workspace: .init(localPathOpener: { openedDefault.append($0.path) }, targetedLocalPathOpener: { url, application in
                chosen = [url.path, application]
                throw PluginHostServiceError.unavailable("The application is not available")
            }))
        func call(_ input: JSONValue) throws -> PluginRuntimeHostServiceRequest {
            try PluginInterfaceContracts.host.resolve(PluginRuntimeHostServiceCall(invocationID: "open", actionID: action.id,
                requestID: "1", name: "open.path", input: input), declaredBy: manifest).get()
        }
        let input: JSONValue = .object(["path": .string("/tmp"), "application": .string("com.example.editor")])
        XCTAssertThrowsError(try broker.execute(request: call(input), for: package, action: action))
        XCTAssertEqual(chosen, ["/tmp", "com.example.editor"])
        XCTAssertEqual(openedDefault, [])
        for plain in [JSONValue.string("/usr"), .object(["path": .string("/usr")])] {
            _ = try broker.execute(request: call(plain), for: package, action: action)
        }
        XCTAssertEqual(openedDefault, ["/usr", "/usr"])
        let editor = JSONValue.string("com.example.editor")
        for invalid: JSONValue in [.object(["path": .string("relative"), "application": editor]), .object(["application": editor]),
                                   .object(["path": .string("/tmp"), "application": .string(" ")]),
                                   .object(["path": .string("/tmp"), "application": .number(1)]),
                                   .object(["path": .string("/tmp"), "application": editor, "arguments": .string("-x")])] {
            XCTAssertThrowsError(try broker.execute(request: call(invalid), for: package, action: action), "\(invalid)")
        }
        XCTAssertTrue(HostCommand.openFolder.isValidInput(input))
    }

    func testKeyboardTargetIsAdditiveToExistingShortcutGrammar() throws {
        let without = try CommandKeyboardShortcutInput(.object(["key": .string("P"), "modifiers": .array([.string("command")])]))
        let with = try CommandKeyboardShortcutInput(.object(["key": .string("P"), "modifiers": .array([.string("command")]), "bundle_id": .string("com.example.editor")]))
        XCTAssertNil(without.bundleID)
        XCTAssertEqual(with.bundleID, "com.example.editor")
        XCTAssertEqual(without.key, with.key)
        XCTAssertEqual(without.modifiers, with.modifiers)
        XCTAssertThrowsError(try CommandKeyboardShortcutInput(.object(["key": .string("P"), "bundle_id": .number(1)])))
    }
}
