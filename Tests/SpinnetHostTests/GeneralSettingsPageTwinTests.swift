import AppKit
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

                try checkAppearance("general/\(name)/\(scale)", scale: scale) {
                    GeneralTwinStage(GeneralSettingsPageView(model: model), size: self.stageSize)
                }
            }
        }
    }

    func testNarrowScrollView() throws {
        let size = NSSize(width: 320, height: 210)
        for scale in scales {
            try checkAppearance("settings-page-scroll/narrow/\(scale)", scale: scale) {
                let column = GeneralSettingsStack()
                column.addRow(HostLabel("Leading edge"))
                let stripes = NSView()
                stripes.wantsLayer = true
                stripes.layer?.backgroundColor = NSColor.systemBlue.cgColor
                stripes.heightAnchor.constraint(equalToConstant: 250).isActive = true
                column.addRow(stripes)
                let page = SettingsPageScrollView(page: .general, column: column, width: 640, top: 28, bottom: 28)
                return GeneralTwinStage(page, size: size)
            }
        }
    }

    func testMasterSwitch() throws {
        for scale in scales {
            for enabled in [true, false] {
                let fixture = try makeGeneralPageFixture()
                let trigger = fixture.model.trigger
                trigger.isEnabled = enabled
                try checkAppearance("general-master/on=\(enabled)/\(scale)", width: 640, scale: scale) {
                    SpinnetMasterSwitchView(trigger: trigger)
                }
            }
        }
    }

    func testMenuBarPreview() throws {
        for scale in scales {
            for enabled in [true, false] {
                try checkAppearance("general-menu-bar/show=\(enabled)/\(scale)", width: 600, scale: scale) {
                    MenuBarPreviewView(showsStatusItem: enabled)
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
                try checkAppearance("general-language/\(state)/\(scale)", scale: scale) {
                    GeneralTwinColumn(InterfaceLanguageRowView(language: language), width: 600)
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
                try checkAppearance("general-developer/\(state)/\(scale)", scale: scale, margin: 36) {
                    let section = DeveloperSettingsSectionView(tools: tools, activation: activation)
                    section.updateHostEnvironment {
                        $0.settingsStage = info
                        $0.settingsStageSpace = section
                    }
                    if state == "notice" {
                        section.generalDescendants(of: PluginSheetButton.self)
                            .first { $0.accessibilityLabel() == "Copy Log Stream Command" }?.performClick(nil)
                    }
                    return GeneralTwinColumn(section, width: 640)
                }
            }
        }
    }
    #endif
}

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
