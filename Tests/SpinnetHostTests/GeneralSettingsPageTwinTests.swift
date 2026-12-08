import AppKit
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class GeneralSettingsPageTwinTests: XCTestCase {
    private let scales: [CGFloat] = [1, 1.5]
    private let stageSize = NSSize(width: 1036, height: 736)

    func testGeneralPage() throws {
        for scale in scales {
            for name in ["on", "off", "approval", "failure", "hidden-item", "relaunch", "quit"] {
                let fixture = try makeGeneralPageFixture(canRelaunch: name == "relaunch")
                let model = fixture.model
                model.appearance.textScale = Double(scale)
                model.trigger.isEnabled = name != "off"
                model.showsStatusItem = name != "hidden-item"
                if name == "approval" {
                    fixture.login.status = .requiresApproval
                    model.launchAtLogin.refresh()
                }
                if name == "failure" {
                    fixture.login.reject = true
                    model.launchAtLogin.setEnabled(true)
                }
                if name == "relaunch" || name == "quit" { model.interfaceLanguage.choice = .simplifiedChinese }

                try twin("general/\(name)/\(scale)", scale: scale) {
                    GeneralTwinStage(GeneralSettingsPageView(model: model), size: self.stageSize)
                } swiftUI: {
                    GeneralTwinPageHost(model: model)
                        .frame(width: self.stageSize.width, height: self.stageSize.height)
                }
            }
        }
    }

    func testNarrowScrollView() throws {
        let size = NSSize(width: 320, height: 210)
        for scale in scales {
            try twin("settings-page-scroll/narrow/\(scale)", scale: scale) {
                let column = GeneralSettingsStack()
                column.addRow(HostLabel("Leading edge"))
                let stripes = NSView()
                stripes.wantsLayer = true
                stripes.layer?.backgroundColor = NSColor.systemBlue.cgColor
                stripes.heightAnchor.constraint(equalToConstant: 250).isActive = true
                column.addRow(stripes)
                let page = SettingsPageScrollView(page: .general, column: column, width: 640, top: 28, bottom: 28)
                return GeneralTwinStage(page, size: size)
            } swiftUI: {
                ScrollView {
                    HostScrolled {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Leading edge").hostFont(size: 13)
                            Color(nsColor: .systemBlue).frame(height: 250)
                        }
                        .frame(width: 640, alignment: .leading)
                        .padding(.vertical, 28)
                        .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("General Page Content")
                .frame(width: size.width, height: size.height)
            }
        }
    }

    func testMasterSwitch() throws {
        for scale in scales {
            for enabled in [true, false] {
                let fixture = try makeGeneralPageFixture()
                let trigger = fixture.model.trigger
                trigger.isEnabled = enabled
                try twin("general-master/on=\(enabled)/\(scale)", width: 640, scale: scale) {
                    SpinnetMasterSwitchView(trigger: trigger)
                } swiftUI: {
                    SpinnetMasterSwitch(trigger: trigger)
                }
            }
        }
    }

    func testMenuBarPreview() throws {
        for scale in scales {
            for enabled in [true, false] {
                try twin("general-menu-bar/show=\(enabled)/\(scale)", width: 600, scale: scale) {
                    MenuBarPreviewView(showsStatusItem: enabled)
                } swiftUI: {
                    MenuBarPreview(showsStatusItem: enabled)
                }
            }
        }
    }

    func testLanguageRow() throws {
        for scale in scales {
            for state in ["system", "relaunch", "quit"] {
                let fixture = try makeGeneralPageFixture(canRelaunch: state == "relaunch")
                let language = fixture.model.interfaceLanguage
                if state != "system" { language.choice = .simplifiedChinese }
                try twin("general-language/\(state)/\(scale)", scale: scale) {
                    GeneralTwinColumn(InterfaceLanguageRowView(language: language), width: 600)
                } swiftUI: {
                    InterfaceLanguageRow(language: language).hostFont(size: 13).frame(width: 600, alignment: .leading)
                }
            }
        }
    }

    #if DEBUG
    func testDeveloperSection() throws {
        for scale in scales {
            for state in ["diagnostics", "working", "failed", "notice"] {
                let fixture = try makeGeneralPageFixture()
                let release = DispatchSemaphore(value: 0)
                defer { release.signal() }
                let tools = makeGeneralDeveloperTools(reinstall: {
                    if state == "working" { release.wait() }
                    throw GeneralPageFixtureError()
                })
                if state == "working" || state == "failed" { tools.reinstallBackgroundComponent() }
                if state == "failed" {
                    let limit = Date(timeIntervalSinceNow: 2)
                    while tools.backgroundComponent == .working, Date() < limit {
                        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
                    }
                    XCTAssertEqual(tools.backgroundComponent, .failed(GeneralPageFixtureError().localizedDescription))
                }
                let activation = fixture.model.activation
                let info = SettingsStageInfo(size: stageSize, soft: true)
                try twin("general-developer/\(state)/\(scale)", scale: scale, margin: 36) {
                    let section = DeveloperSettingsSectionView(tools: tools, activation: activation)
                    section.updateHostEnvironment {
                        $0.settingsStage = info
                        $0.settingsStageSpace = section
                    }
                    if state == "notice" {
                        section.generalDescendants(of: GeneralSettingsButton.self)
                            .first { $0.accessibilityLabel() == "Copy Log Stream Command" }?.performClick(nil)
                    }
                    return GeneralTwinColumn(section, width: 640)
                } swiftUI: {
                    DeveloperTwinReference(width: 640) {
                        DeveloperSettingsSection(tools: tools, activation: activation, diagnostics: tools.diagnostics(),
                                                 notice: state == "notice" ? localized("Log stream command copied") : nil)
                            .hostFont(size: 13)
                            .environment(\.settingsStage, info)
                            .coordinateSpace(name: StageGlass.space)
                    }
                }
            }
        }
    }
    #endif
}

private struct GeneralTwinPageHost: NSViewRepresentable {
    let model: SettingsWindowModel

    func makeNSView(context: Context) -> NSView {
        makeSettingsPageHost(appearance: model.appearance, soft: true, page: .general) {
            GeneralSettingsView(model: model, launchAtLogin: model.launchAtLogin, pluginUpdates: model.pluginUpdates,
                                interfaceLanguage: model.interfaceLanguage)
        }
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// Give the section its final width during the fitting pass. The twin's
/// canvas has no measured height yet, so let the column grow below it.
private final class GeneralTwinColumn: HostView {
    private let column: NSView

    init(_ column: NSView, width: CGFloat) {
        self.column = column
        super.init()
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.widthAnchor.constraint(equalToConstant: width)
        ])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var fittingSize: NSSize {
        layoutSubtreeIfNeeded()
        return column.fittingSize
    }
}

private final class GeneralTwinStage: HostView {
    private let size: NSSize

    init(_ page: NSView, size: NSSize) {
        self.size = size
        super.init()
        pinGeneralContent(page)
        updateHostEnvironment {
            $0.settingsStage = SettingsStageInfo(size: size, soft: true)
            $0.settingsStageSpace = self
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override var intrinsicContentSize: NSSize { size }
}

#if DEBUG
/// Standalone hosting exposes SwiftUI's backing NSSwitch next to the named
/// Toggle element. Compare the Toggle that the Settings page presents.
private struct DeveloperTwinReference<Content: View>: NSViewRepresentable {
    let width: CGFloat
    @ViewBuilder let content: () -> Content
    @Environment(\.hostTextScale) private var scale

    func makeNSView(context: Context) -> NSView {
        DeveloperTwinHostingView(rootView: content()
            .environment(\.hostTextScale, scale)
            .frame(width: width, alignment: .topLeading))
    }

    func updateNSView(_ view: NSView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        nsView.fittingSize
    }
}

private final class DeveloperTwinHostingView<Content: View>: NSHostingView<Content> {
    override func accessibilityChildren() -> [Any]? {
        withoutBackingSwitch(super.accessibilityChildren())
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        let value = super.accessibilityAttributeValue(attribute)
        return attribute == .children ? withoutBackingSwitch(value as? [Any]) : value
    }

    private func withoutBackingSwitch(_ children: [Any]?) -> [Any]? {
        children?.filter { !($0 is NSSwitch) }
    }
}
#endif
