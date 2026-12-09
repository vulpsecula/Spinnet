import AppKit
import SpinnetCore
import SwiftUI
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
                    try twin("privacy/\(scenario)/\(Int(height))/\(scale)", scale: scale) {
                        PrivacyTwinStage(PrivacySettingsPageView(model: fixture.model, privacy: fixture.privacy,
                                                                 clipboardHistory: fixture.clipboard, openURL: { _ in false }),
                                         size: size)
                    } swiftUI: {
                        PrivacyTwinPage(fixture: fixture).frame(width: size.width, height: size.height)
                    }
                }
            }
        }
    }

    func testClipboardCard() throws {
        for scale: CGFloat in [1, 1.5] {
            for state in ["off", "collecting", "paused"] {
                let fixture = try makePrivacyPageFixture(scale: scale)
                fixture.clipboard.collectionEnabled = state != "off"
                fixture.clipboard.collectionPaused = state == "paused"
                fixture.clipboard.addExcludedApplication(bundleID: "com.apple.finder")
                fixture.clipboard.addExcludedApplication(bundleID: "org.example.uninstalled")
                try twin("privacy/clipboard/\(state)/\(scale)", width: 680, scale: scale) {
                    PrivacyTwinStage(ClipboardHistorySettingsCardView(model: fixture.clipboard))
                } swiftUI: {
                    PrivacyClipboardReference {
                        PrivacyCardReference { fixture.original.clipboardCard }
                    }
                }
            }
        }
    }

    func testPluginCard() throws {
        for scale: CGFloat in [1, 1.5] {
            for state in ["loading", "no-match", "closed", "open", "more"] {
                let fixture = try makePrivacyPageFixture(scale: scale)
                let manifests = state == "loading" ? [] : try (0..<(state == "more" ? 23 : 1)).map(makePrivacyPlugin)
                let refused = RefusedPlugin(id: PluginID("example.refused"), manifest: nil, reason: "Unsupported version")
                let model = PluginDataManagementModel(manifests: { manifests }, refused: { manifests.isEmpty ? [] : [refused] })
                model.runInBackground = state == "loading" ? { _ in } : { $0() }
                model.deliver = { $0() }
                model.retainedPluginData = { [RetainedPluginData(id: PluginID("example.removed"), name: "Removed", source: .unknown)] }
                model.refresh()
                if state == "no-match" { model.search = "Does not exist" }
                if state == "open", let manifest = manifests.first {
                    fixture.privacy.setCapabilityDecision(.granted, for: manifest.id, pluginVersion: manifest.version,
                                                          capability: .readSelectedText)
                    model.toggleDetails(manifest.id)
                }
                let reference = PrivacyCardReference {
                    PluginDataManagementView(model: model, privacy: fixture.privacy)
                        .padding(.horizontal, 20).padding(.vertical, 2).settingsCard()
                }
                let height = try measuredPluginCardHeight(reference, scale: scale)
                try twin("privacy/plugins/\(state)/\(scale)", width: 680, scale: scale) {
                    PrivacyTwinStage(PluginDataManagementCardView(model: model, privacy: fixture.privacy))
                } swiftUI: {
                    reference.frame(height: height, alignment: .topLeading)
                }
            }
        }
    }
    /// Give the LazyVStack room to realize its rows before measuring the card.
    private func measuredPluginCardHeight<Content: View>(_ reference: Content, scale: CGFloat) throws -> CGFloat {
        var height: CGFloat?
        let root = reference.background {
            GeometryReader { geometry in
                Color.clear.preference(key: PrivacyCardHeightKey.self, value: geometry.size.height)
            }
        }
        .onPreferenceChange(PrivacyCardHeightKey.self) { height = $0 }
        .frame(width: 680, height: 1200, alignment: .topLeading)
        .environment(\.hostTextScale, scale)
        let host = NSHostingView(rootView: root)
        let frame = NSRect(x: 0, y: 0, width: 680, height: 1200)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        host.layoutSubtreeIfNeeded()
        return try XCTUnwrap(height)
    }


}

@MainActor
struct PrivacyPageFixture {
    let model: SettingsWindowModel
    let privacy: PrivacyPermissionsModel
    let clipboard: ClipboardHistorySettingsModel
    let counters: PrivacyPageCounters
    let finishBackgroundEnable: (() -> Void)?

    var original: PrivacySettingsView {
        PrivacySettingsView(pluginData: model.pluginData, privacy: privacy,
                            clipboardCollectionEnabled: Binding(get: { clipboard.collectionEnabled }, set: { clipboard.collectionEnabled = $0 }),
                            clipboardCollectionPaused: Binding(get: { clipboard.collectionPaused }, set: { clipboard.collectionPaused = $0 }),
                            clipboardRetention: Binding(get: { clipboard.retention }, set: { clipboard.retention = $0 }),
                            clipboardCollectionStatus: clipboard.status, clearHistory: { clipboard.clear() },
                            turnOffHistory: clipboard.turnOff, excludedApplications: clipboard.excludedApplications,
                            addExcludedApplication: clipboard.addExcludedApplication, removeExcludedApplication: clipboard.removeExcludedApplication,
                            exclusionsFocus: clipboard.exclusionsFocus, openURL: { _ in false },
                            backgroundOperationsStatus: privacy.backgroundOperationsStatus,
                            backgroundOperationsError: privacy.backgroundOperationsError,
                            backgroundOperationsEnabling: privacy.backgroundOperationsEnabling,
                            manageBackgroundOperations: privacy.manageBackgroundOperations)
    }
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

private struct PrivacyTwinPage: NSViewRepresentable {
    let fixture: PrivacyPageFixture

    func makeNSView(context: Context) -> NSView {
        makeSettingsPageHost(appearance: fixture.model.appearance, soft: true, page: .privacyAndPermissions) {
            HostedPrivacySettings(model: fixture.model, privacy: fixture.privacy, clipboardHistory: fixture.clipboard, openURL: { _ in false })
        }
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }
}

/// A standalone hosting view also exposes the backing NSSwitch. The page
/// exposes the two named Toggle elements, which are the ones to compare.
private struct PrivacyClipboardReference<Content: View>: NSViewRepresentable {
    @ViewBuilder let content: () -> Content
    @Environment(\.hostTextScale) private var scale

    func makeNSView(context: Context) -> NSView {
        ClipboardTwinHostingView(rootView: content().environment(\.hostTextScale, scale).frame(width: 680))
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        nsView.fittingSize
    }
}

private final class ClipboardTwinHostingView<Content: View>: NSHostingView<Content> {
    override func accessibilityChildren() -> [Any]? {
        super.accessibilityChildren()?.filter { !($0 is NSSwitch) }
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        let value = super.accessibilityAttributeValue(attribute)
        if attribute == .children { return (value as? [Any])?.filter { !($0 is NSSwitch) } }
        return value
    }
}

private struct PrivacyCardReference<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .hostFont(size: 13)
            .environment(\.settingsStage, SettingsStageInfo(size: NSSize(width: 680, height: 1100), soft: true))
            .coordinateSpace(name: StageGlass.space)
    }
}


private enum PrivacyCardHeightKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}
