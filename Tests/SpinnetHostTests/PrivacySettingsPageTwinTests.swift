import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class PrivacySettingsPageTwinTests: XCTestCase {
    func testPage() throws {
        try comparePages(["board", "not-enabled", "approval", "unavailable", "error", "working"])
    }

    func testPageWithScreenRecordingRestart() throws {
        try comparePages(["restart"])
    }

    private func comparePages(_ scenarios: [String]) throws {
        for scale: CGFloat in [1, 1.5] {
            for scenario in scenarios {
                let fullHeight: CGFloat = scale == 1.5 ? 1900 : 1700
                for height in [736, fullHeight] {
                    let fixture = try makePrivacyPageFixture(scenario: scenario, scale: scale)
                    defer { fixture.finishBackgroundEnable?() }
                    if scenario == "board" {
                        fixture.model.pluginData.retainedPluginData = {
                            (1...8).map { RetainedPluginData(id: PluginID("example.retained\($0)"),
                                                             name: "Retained Plugin \($0)", source: .unknown) }
                        }
                    }
                    let size = NSSize(width: 1036, height: height)
                    try checkAppearance("privacy/\(scenario)/\(Int(height))/\(scale)", scale: scale) {
                        PrivacyTwinStage(PrivacySettingsPageView(model: fixture.model, privacy: fixture.privacy,
                                                                 clipboardHistory: fixture.clipboard, openURL: { _ in false }),
                                         size: size)
                    }
                }
            }
        }
    }

    func testClipboardCard() throws {
        for scale: CGFloat in [1, 1.5] {
            for state in ["off", "collecting"] {
                let fixture = try makePrivacyPageFixture(scale: scale)
                fixture.clipboard.collectionEnabled = state != "off"
                fixture.clipboard.addExcludedApplication(bundleID: "com.apple.finder")
                fixture.clipboard.addExcludedApplication(bundleID: "org.example.uninstalled")
                try checkAppearance("privacy/clipboard/\(state)/\(scale)", width: 680, scale: scale) {
                    PrivacyTwinStage(ClipboardHistoryCardView(model: fixture.clipboard))
                }
            }
        }
    }

    func testPluginCards() throws {
        for scale: CGFloat in [1, 1.5] {
            for state in ["no-match", "closed", "open", "search"] {
                let fixture = try makePrivacyPageFixture(scale: scale)
                let manifests = try (0..<4).map(makePrivacyPlugin)
                let model = PluginDataManagementModel(manifests: { manifests }, refused: { [] })
                model.runInBackground = { $0() }
                model.deliver = { $0() }
                model.retainedPluginData = { [RetainedPluginData(id: PluginID("example.removed"), name: "Removed", source: .unknown)] }
                model.keptData = { _ in PluginKeptData(credentialCount: 1, bytes: 48_000) }
                model.refresh()
                for manifest in manifests.dropLast() {
                    fixture.privacy.setCapabilityDecision(.granted, for: manifest.id, pluginVersion: manifest.version,
                                                          capability: .readSelectedText)
                }
                model.search = ["no-match": "Does not exist", "search": "Plugin 1"][state] ?? ""
                try checkAppearance("privacy/reach/\(state)/\(scale)", width: 680, scale: scale) {
                    let card = PluginReachCardView(model: model, privacy: fixture.privacy) { _ in }
                    if state == "open" { card.toggle(.selection) }
                    return PrivacyTwinStage(card)
                }
                if state == "closed" {
                    try checkAppearance("privacy/data/\(scale)", width: 680, scale: scale) {
                        PrivacyTwinStage(PluginDataCardView(model: model))
                    }
                }
            }
        }
    }
}

@MainActor
struct PrivacyPageFixture {
    let model: SettingsWindowModel
    let privacy: PrivacyPermissionsModel
    let clipboard: ClipboardHistorySettingsModel
    let counters: PrivacyPageCounters
    let finishBackgroundEnable: (() -> Void)?

}

@MainActor
final class PrivacyPageCounters {
    var systemChecks = 0
    var backgroundChecks = 0
    var pluginRefreshes = 0
}

extension XCTestCase {
    @MainActor
    func makePrivacyPageFixture(scenario: String = "board", scale: CGFloat = 1,
                                store: ClipboardHistoryStore? = nil) throws -> PrivacyPageFixture {
        let suite = "PrivacySettingsPageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let editor = try makeEditor()
        let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: defaults)
        model.appearance.textScale = Double(scale)
        let counters = PrivacyPageCounters()
        model.pluginData.runInBackground = { $0() }
        model.pluginData.deliver = { $0() }
        model.pluginData.retainedPluginData = { counters.pluginRefreshes += 1; return [] }
        let background: HostBackgroundOperationsStatus = switch scenario {
        case "not-enabled", "error", "working": .notEnabled
        case "approval": .approvalRequired
        case "unavailable": .unavailable
        default: .enabled
        }
        let enableGate = scenario == "working" ? DispatchSemaphore(value: 0) : nil
        let privacy = PrivacyPermissionsModel(grantStore: PluginCapabilityGrantStore(),
                                              manifests: { editor.installedPlugins.manifests },
                                              accessibilityPermissionCheck: { counters.systemChecks += 1; return scenario == "restart" },
                                              defaults: defaults, screenRecordingPermissionCheck: { false },
                                              screenRecordingPermissionRequest: { false },
                                              backgroundOperationsCheck: { background },
                                              backgroundOperationsRequest: { completion in counters.backgroundChecks += 1; completion(background) },
                                              backgroundOperationsEnable: {
            if let enableGate { _ = enableGate.wait(timeout: .now() + 30) }
            throw NSError(domain: "PrivacySettingsPageTests", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Could not enable Background Operations."])
        }, enablesBackgroundOperationsAsynchronously: scenario == "working")
        if scenario == "restart" {
            privacy.canRelaunch = true
            privacy.performAction(for: .screenRecording, openURL: { _ in false })
        }
        if scenario == "error" || scenario == "working" { privacy.manageBackgroundOperations() }
        return PrivacyPageFixture(model: model, privacy: privacy,
                                  clipboard: ClipboardHistorySettingsModel(store: store, defaults: defaults), counters: counters,
                                  finishBackgroundEnable: enableGate.map { gate in { gate.signal() } })
    }

    func makePrivacyPlugin(_ index: Int) throws -> PluginManifest {
        let command = CommandDeclaration(id: CommandID("privacy.run"), title: "Run", execution: .javascript, script: "run.js")
        return try PluginManifest(id: PluginID("com.example.privacy\(index)"), name: "Privacy Plugin \(index)",
                                  version: "1.0.0", icon: .symbol("camera.viewfinder"),
                                  capabilities: [.readSelectedText, .writeClipboard],
                                  optionalCapabilities: [.writeClipboard], commands: [command])
    }
}

private final class PrivacyTwinStage: HostView {
    private let size: NSSize?

    init(_ content: NSView, size: NSSize? = nil) {
        self.size = size
        super.init()
        pinGeneralContent(content)
        updateHostEnvironment {
            $0.settingsStage = SettingsStageInfo(size: size ?? NSSize(width: 680, height: 1100), soft: true)
            $0.settingsStageSpace = self
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override var intrinsicContentSize: NSSize { size ?? super.intrinsicContentSize }
}
