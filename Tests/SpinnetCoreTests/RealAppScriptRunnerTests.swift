import AppKit
import Carbon
import Darwin
import XCTest
import SpinnetCore
import SpinnetPluginTestKit
import SpinnetTestSupport

/// No script in the default tests names a running App or reads user data.
final class RealAppScriptRunnerTests: XCTestCase {
    private static var packagedApp: URL?

    /// The runner inside an App, where Spinnet ships it: the sandbox makes
    /// Apps unreadable, so the bare build product can work where this fails.
    private var helper: URL {
        get throws {
            let path = "Contents/Helpers/SpinnetAppScriptRunner"
            if let app = Self.packagedApp { return app.appendingPathComponent(path) }
            let app = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/Fixture.app")
            let runner = app.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: runner.deletingLastPathComponent(), withIntermediateDirectories: true)
            Self.packagedApp = app
            try FileManager.default.copyItem(at: XCTUnwrap(PluginTestHelper.locateAppScriptRunner()), to: runner)
            return runner
        }
    }

    override class func tearDown() {
        if let app = packagedApp { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        packagedApp = nil
        super.tearDown()
    }

    private func run(_ body: String, arguments: [JSONValue] = [], parameters: String = "",
                     sourcePrefix: String = "", target: AppScriptRunnerHeader = .init(bundleID: "com.example.fixture", appPath: "/System/Applications/Calculator.app"),
                     control: ActionExecutionControl = .init()) throws -> JSONValue {
        try AppScriptRunnerProcess.run(executable: helper, header: target,
            request: .init(source: sourcePrefix + "\non probe(\(parameters))\n\(body)\nend probe", handler: "probe", arguments: arguments),
            control: control)
    }

    private func requireConfinedRun() throws {
        let result = try run("return 42")
        XCTAssertEqual(result, .number(42))
    }

    // A failed sandbox entry cannot satisfy a denial test.
    private func refused(_ body: String, prefix: String = "", file: StaticString = #filePath, line: UInt = #line) throws {
        try requireConfinedRun()
        XCTAssertThrowsError(try run(body, sourcePrefix: prefix), file: file, line: line) {
            guard case PluginHostServiceError.appScriptFailed = $0 else {
                return XCTFail("Expected a script error, got \($0)", file: file, line: line)
            }
        }
    }

    func testTypedValueRoundTrip() throws {
        let values: [JSONValue] = [.null, .bool(true), .number(9.5), .string("a \"quoted\" string"), .array([.number(3)]), .object(["custom": .string("data")])]
        XCTAssertEqual(try run("return v", arguments: [.array(values)], parameters: "v"), .array(values))
    }

    func testScriptErrorsAndBuiltInRecordKeys() throws {
        try requireConfinedRun()
        XCTAssertThrowsError(try run("error \"fixture error\" number 123")) {
            XCTAssertEqual($0 as? PluginHostServiceError, .appScriptFailed(number: 123, message: "fixture error"))
        }
        XCTAssertThrowsError(try run("error \"fixture error\" number -1708")) {
            XCTAssertEqual($0 as? PluginHostServiceError, .appScriptFailed(number: -1708, message: "fixture error"))
        }
        XCTAssertThrowsError(try run("return {name:\"fixture\"}"))
    }

    func testPlainShellIsRefused() throws { try refused("do shell script \"printf fixture\"") }
    func testNestedShellIsRefused() throws { try refused("run script \"do shell script \\\"printf fixture\\\"\"") }
    func testNSTaskIsRefused() throws {
        try refused("""
        set task to current application's NSTask's alloc()'s init()
        task's setLaunchPath:"/usr/bin/true"
        task's |launch|()
        """, prefix: "use framework \"Foundation\"\nuse scripting additions")
    }

    func testClipboardIsRefused() throws {
        // A unique named pasteboard can never contain the user's clipboard.
        try refused("""
        set pb to current application's NSPasteboard's pasteboardWithName:"spinnet-test-\(UUID().uuidString)"
        if pb is missing value then error "Pasteboard refused"
        set ok to pb's setString:"fixture" forType:"public.utf8-plain-text"
        if not (ok as boolean) then error "Pasteboard refused"
        """, prefix: "use framework \"AppKit\"\nuse scripting additions")
    }

    func testHomeFileIsRefused() throws {
        // The test's own sentinel is the only file the script attempts to read.
        let file = TestRepository.root.appendingPathComponent(".app-script-fixture-\(UUID().uuidString)")
        try Data("fixture secret".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try refused("read POSIX file \"\(file.path)\"")
    }

    func testNetworkIsRefused() throws {
        try requireConfinedRun()
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return XCTFail("A loopback listener could not be opened") }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, listen(fd, 1) == 0 else { return XCTFail("A loopback listener could not be bound") }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        guard withUnsafeMutablePointer(to: &address, { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }) == 0 else { return XCTFail("Loopback address could not be read") }
        let port = UInt16(bigEndian: address.sin_port)
        let request = DispatchSemaphore(value: 0)
        let stopped = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            var pollDescriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            if poll(&pollDescriptor, 1, 4000) > 0 {
                let client = accept(fd, nil, nil)
                if client >= 0 {
                    request.signal()
                    let response = Data("HTTP/1.1 200 OK\r\nContent-Length: 7\r\n\r\nfixture".utf8)
                    _ = response.withUnsafeBytes { Darwin.send(client, $0.baseAddress, $0.count, 0) }
                    close(client)
                }
            }
            stopped.signal()
        }
        defer { _ = stopped.wait(timeout: .now() + 5) }
        XCTAssertThrowsError(try run("""
        set url to current application's NSURL's URLWithString:"http://127.0.0.1:\(port)/"
        set data to current application's NSData's dataWithContentsOfURL:url
        if data is missing value then error "Network refused"
        return data's |length|() as integer
        """, sourcePrefix: "use framework \"Foundation\"\nuse scripting additions"))
        XCTAssertEqual(request.wait(timeout: .now()), .timedOut, "The runner connected to the loopback listener")
    }

    func testDisplayDialogIsRefused() throws { try refused("display dialog \"Fixture\" giving up after 1") }

    func testOtherAppBundleIsUnreadable() throws {
        try refused("read POSIX file \"/System/Applications/TextEdit.app/Contents/Info.plist\"")
    }

    /// A script uses its App's own terms, which are read from that App while
    /// the script compiles. This App lies outside `/System`, which every
    /// runner may read, and is never opened.
    func testTheTargetsOwnTermsCompile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let contents = folder.appendingPathComponent("Terms.app/Contents")
        for name in ["MacOS", "Resources"] {
            try FileManager.default.createDirectory(at: contents.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let info = ["CFBundleIdentifier": "com.example.terms", "CFBundleName": "Terms", "CFBundleExecutable": "Terms",
                    "CFBundlePackageType": "APPL", "OSAScriptingDefinition": "Terms.sdef"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        try Data("#!/bin/sh\n".utf8).write(to: contents.appendingPathComponent("MacOS/Terms"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: contents.appendingPathComponent("MacOS/Terms").path)
        try Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE dictionary SYSTEM "file://localhost/System/Library/DTDs/sdef.dtd">
        <dictionary title="Terms"><suite name="Terms" code="Trms" description="Fixture">
        <command name="calibrate gauge" code="TrmsCalG" description="Fixture"/>
        </suite></dictionary>
        """.utf8).write(to: contents.appendingPathComponent("Resources/Terms.sdef"))
        let path = contents.deletingLastPathComponent().path
        let body = """
        if false then tell application "\(path)" to calibrate gauge
        return 42
        """
        XCTAssertThrowsError(try run(body), "Another App's terms stay unreadable")
        XCTAssertEqual(try run(body, target: .init(bundleID: "com.example.terms", appPath: path)), .number(42))
    }

    func testEnvironmentIsEmpty() throws {
        let key = "SPINNET_APP_SCRIPT_SENTINEL"
        let previous = getenv(key).map { String(cString: $0) }
        setenv(key, "fixture", 1)
        defer { if let previous { setenv(key, previous, 1) } else { unsetenv(key) } }
        XCTAssertEqual(try run("return system attribute \"SPINNET_APP_SCRIPT_SENTINEL\""), .string(""))
    }

    func testCancellationStopsAConfinedRun() throws {
        try requireConfinedRun()
        let control = ActionExecutionControl()
        let start = ProcessInfo.processInfo.systemUptime
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { control.stop(.cancelled) }
        XCTAssertThrowsError(try run("repeat\nend repeat", control: control)) {
            XCTAssertEqual($0 as? PluginRuntimeError, .cancelled)
        }
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 2)
    }

    /// Stopping a runner breaks its pipes; the caller still learns what
    /// stopped it, not that an answer was cut short.
    func testAStoppedRunnerReportsItsCauseOverABrokenAnswer() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("#!/bin/sh\necho ready\n/bin/sleep 0.2\nprintf partial\nexec /bin/sleep 10\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        let control = ActionExecutionControl()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { control.stop(.timedOut) }
        XCTAssertThrowsError(try AppScriptRunnerProcess.run(executable: file,
            header: .init(bundleID: "com.example.fixture", appPath: "/System/Applications/Calculator.app"),
            request: .init(source: "", handler: "probe", arguments: []), control: control)) {
            XCTAssertEqual($0 as? PluginRuntimeError, .timedOut)
        }
    }

    func testOptInConsentedTargetAndOtherRunningApp() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let id = environment["SPINNET_TEST_APP_SCRIPT_TARGET"],
              let other = environment["SPINNET_TEST_APP_SCRIPT_OTHER"] else {
            throw XCTSkip("Opt in with two already-running Apps and existing Automation consent")
        }
        let apps = NSWorkspace.shared.runningApplications
        let app = try XCTUnwrap(apps.first { $0.bundleIdentifier == id })
        _ = try XCTUnwrap(apps.first { $0.bundleIdentifier == other })
        let url = try XCTUnwrap(app.bundleURL).resolvingSymlinksInPath()
        for target in [id, other] {
            let descriptor = NSAppleEventDescriptor(bundleIdentifier: target)
            guard AEDeterminePermissionToAutomateTarget(descriptor.aeDesc, typeWildCard, typeWildCard, false) == noErr else {
                throw XCTSkip("Automation consent must already be granted for both Apps")
            }
        }
        let header = AppScriptRunnerHeader(bundleID: id, appPath: url.path)
        // AppleScript answers some properties, such as `name`, by itself;
        // counting windows sends the App an event.
        guard case .number = try run("tell application id \"\(id)\" to count windows", target: header) else { return XCTFail("The target did not count its windows") }
        XCTAssertThrowsError(try run("tell application id \"\(other)\" to count windows", target: header))
        XCTAssertThrowsError(try run("tell application id \"\(id)\"\ndo shell script \"printf fixture\"\nend tell", target: header))
    }
}
