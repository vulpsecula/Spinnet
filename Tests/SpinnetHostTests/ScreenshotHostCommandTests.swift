import SpinnetTestSupport
import SpinnetCore
import XCTest
@testable import SpinnetHost

/// Screenshots are a Host feature: three capture Host Commands, run by the
/// Screenshot Plugin's one Preset, and a Host setting for what happens
/// afterwards. The capture adapter is a closure here; `NativeScreenCaptureTests` covers the real one.
final class ScreenshotHostCommandTests: XCTestCase {

    // MARK: - The Screenshot Plugin

    func testScreenshotIsOnePluginWithSiblingCaptureCommands() throws {
        let registry = PluginRegistry()
        for package in try OfficialPluginFixtures.hostCommandPlugins() { try registry.register(package) }

        let presets = registry.menuItemPresets().filter { $0.name == "Screenshot" }
        XCTAssertEqual(presets.count, 1)
        let preset = try XCTUnwrap(presets.first)
        XCTAssertEqual(preset.pluginID, PluginID("com.spinnet.builtin.screenshot"))
        XCTAssertEqual(preset.commands.map(\.id.rawValue),
                       ["builtin.capture_area", "builtin.capture_full_screen", "builtin.capture_window"])
        XCTAssertEqual(preset.commands.map(\.hostServiceID), Array(repeating: "screen.capture", count: 3))
        XCTAssertEqual(preset.commands.map { $0.fixedInput?.value(atPointer: "/source") },
                       [.string("area"), .string("fullscreen"), .string("window")])
        XCTAssertEqual(preset.commands.map(\.title), ["Capture Area", "Capture Full Screen", "Capture Window"])
        XCTAssertTrue(preset.commands.allSatisfy { !$0.isConfigurable && $0.explanation != nil })

        let declaration = preset.declaration
        XCTAssertEqual(declaration.readiness, .readyToUse)
        XCTAssertEqual(declaration.defaultPrimaryCommandID?.rawValue, "builtin.capture_area")
        XCTAssertEqual(declaration.defaultAlternateCommandIDs.map(\.rawValue),
                       ["builtin.capture_full_screen", "builtin.capture_window"])
        let manifest = try XCTUnwrap(registry.package(for: preset.pluginID)).manifest
        XCTAssertEqual(manifest.capabilities, [.captureScreen])
    }

    // MARK: - Running the Host Commands

    func testEachCaptureHostCommandAsksTheCaptureServiceForItsSource() throws {
        let (package, registry, grants) = try screenshotPackage()
        grant(package, in: grants)
        var captures: [ScreenCaptureSource] = []
        let runner = HostActionRunner(executor: executor(grants: grants, permissions: { _ in true },
                                                         capture: { captures.append($0) }))

        for command in package.manifest.commands {
            let outcome = runner.invoke(try action(command, in: package), using: registry)
            guard case .succeeded = outcome.terminal else { return XCTFail("\(command.id): \(outcome.terminal)") }
        }
        XCTAssertEqual(captures, [.area, .fullScreen, .window])
    }

    func testCapturingNeedsTheGrantAndScreenRecording() throws {
        let (package, registry, grants) = try screenshotPackage()
        var screenRecording = false
        var captures = 0
        let runner = HostActionRunner(executor: executor(grants: grants, permissions: { $0 == .screenRecording && screenRecording },
                                                         capture: { _ in captures += 1 }))
        let area = try action(package.manifest.commands[0], in: package)

        guard case .failed(let denied) = runner.invoke(area, using: registry).terminal else { return XCTFail() }
        XCTAssertEqual(denied.category, .capabilityDenied)

        grant(package, in: grants)
        guard case .failed(let missing) = runner.invoke(area, using: registry).terminal else { return XCTFail() }
        XCTAssertEqual(missing.category, .systemPermissionDenied)
        XCTAssertEqual(captures, 0)

        screenRecording = true
        guard case .succeeded = runner.invoke(area, using: registry).terminal else { return XCTFail() }
        XCTAssertEqual(captures, 1)
    }

    /// A capture that cannot start, such as a second one while the first is
    /// on screen, fails the Action with the service's reason.
    func testACaptureThatCannotStartFailsTheActionWithItsReason() throws {
        let (package, registry, grants) = try screenshotPackage()
        grant(package, in: grants)
        let runner = HostActionRunner(executor: executor(grants: grants, permissions: { _ in true }, capture: { _ in
            throw PluginHostServiceError.unavailable("A screenshot is already in progress")
        }))
        guard case .failed(let failure) = runner.invoke(try action(package.manifest.commands[1], in: package),
                                                         using: registry).terminal else { return XCTFail() }
        XCTAssertEqual(failure.category, .hostServiceFailed)
        XCTAssertTrue(failure.message.contains("already in progress"), failure.message)
    }

    /// The Menu Item stays in place, marked with the Screenshots repair,
    /// while the settings save to a folder that is gone; copying alone never
    /// looks at the folder.
    func testTheSettingsFolderDecidesAvailabilityOnlyWhenTheSettingsSave() throws {
        let (package, _, _) = try screenshotPackage()
        let area = try action(package.manifest.commands[0], in: package)
        let gone = "/nonexistent/\(UUID().uuidString)"
        XCTAssertEqual(HostResourceAvailability.missingReason(
            for: area, screenshotSettings: ScreenshotSettings(afterCapture: .saveToFolder, saveFolder: gone)),
                       .saveFolderUnavailable)
        XCTAssertNil(HostResourceAvailability.missingReason(
            for: area, screenshotSettings: ScreenshotSettings(afterCapture: .copyToClipboard, saveFolder: gone)))
        let temporary = FileManager.default.temporaryDirectory.path
        XCTAssertNil(HostResourceAvailability.missingReason(
            for: area, screenshotSettings: ScreenshotSettings(afterCapture: .copyAndSave, saveFolder: temporary)))
    }

    // MARK: - The Screenshot Plugin Settings

    func testTheSettingsModelRemembersEachChangeAndReportsIt() throws {
        let suite = "Spinnet.screenshot-settings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = ScreenshotSettingsModel(defaults: defaults)
        var changes = 0
        model.onChange = { changes += 1 }
        XCTAssertEqual(model.settings, ScreenshotSettings())

        model.afterCapture = .copyAndSave
        model.format = .jpeg
        model.saveFolder = FileManager.default.temporaryDirectory.path
        XCTAssertEqual(changes, 3)
        XCTAssertEqual(ScreenshotSettings(defaults: defaults), model.settings)
        XCTAssertEqual(ScreenshotSettingsModel(defaults: defaults).settings, model.settings)
    }

    func testTheSettingsModelWarnsOnlyWhenACaptureThatSavesCannotUseTheFolder() throws {
        let suite = "Spinnet.screenshot-settings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = ScreenshotSettingsModel(defaults: defaults)
        model.saveFolder = "/nonexistent/\(UUID().uuidString)"
        XCTAssertNil(model.folderProblem, "Copying does not use the folder")
        model.afterCapture = .saveToFolder
        XCTAssertNotNil(model.folderProblem)
        model.saveFolder = FileManager.default.temporaryDirectory.path
        XCTAssertNil(model.folderProblem)
    }

    // MARK: - Support

    private func screenshotPackage() throws -> (PluginPackage, PluginRegistry, PluginCapabilityGrantStore) {
        let package = try XCTUnwrap(try OfficialPluginFixtures.hostCommandPlugins().first {
            $0.manifest.id == PluginID("com.spinnet.builtin.screenshot")
        })
        let registry = PluginRegistry()
        try registry.register(package)
        return (package, registry, PluginCapabilityGrantStore())
    }

    private func grant(_ package: PluginPackage, in grants: PluginCapabilityGrantStore) {
        grants.agree(to: package.manifest)
    }

    private func action(_ command: CommandDeclaration, in package: PluginPackage) throws -> ActionConfiguration {
        try ActionConfiguration(id: ActionID(UUID().uuidString), pluginID: package.manifest.id, command: command, input: .null)
    }

    private func executor(
        grants: PluginCapabilityGrantStore,
        permissions: @escaping (PluginSystemPermission) -> Bool,
        capture: @escaping (ScreenCaptureSource) throws -> Void
    ) -> AppKitHostCommandExecutor {
        AppKitHostCommandExecutor(grantStore: grants, systemPermissionCheck: permissions, screenCapture: capture)
    }
}
