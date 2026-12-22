import AppKit
import QuartzCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class GeneralSettingsPageBehaviorTests: XCTestCase {
    func testControlsUpdateTheirModelsAndReflectChangesInPlace() throws {
        var relaunched = false
        let fixture = try makeGeneralPageFixture(canRelaunch: true) { relaunched = true }
        let model = fixture.model
        fixture.login.status = .requiresApproval
        model.launchAtLogin.refresh()
        let page = GeneralSettingsPageView(model: model)
        let window = mount(page)

        let master = try XCTUnwrap(page.generalDescendants(of: GlassStateSwitch.self).first)
        let launch = try XCTUnwrap(page.generalDescendants(of: NSSwitch.self).first { $0.accessibilityLabel() == "Launch at Login" })
        let status = try XCTUnwrap(page.generalDescendants(of: NSSwitch.self).first { $0.accessibilityLabel() == "Show Status Item" })
        let retention = try XCTUnwrap(page.generalDescendants(of: SettingsCapsulePopUpButton.self).first {
            $0.accessibilityLabel() == "Remove Ended Tasks"
        })
        let language = try XCTUnwrap(page.generalDescendants(of: SettingsCapsulePopUpButton.self).first {
            $0.accessibilityLabel() == "Language"
        })
        let loginSettings = try XCTUnwrap(page.generalDescendants(of: PanelPillButton.self).first {
            $0.accessibilityLabel() == "Open Login Items Settings"
        })
        let welcome = try XCTUnwrap(page.generalDescendants(of: PanelPillButton.self).first {
            $0.accessibilityLabel() == "Open Welcome Guide"
        })

        let previousEnabled = model.trigger.isEnabled
        XCTAssertTrue(master.accessibilityPerformPress())
        XCTAssertEqual(model.trigger.isEnabled, !previousEnabled)
        XCTAssertTrue(launch.sendAction(launch.action, to: launch.target))
        XCTAssertEqual(fixture.login.status, .enabled)
        status.state = .off
        XCTAssertTrue(status.sendAction(status.action, to: status.target))
        XCTAssertFalse(model.showsStatusItem)
        try select("After 7 days", from: retention)
        XCTAssertEqual(model.endedTaskRetention, .sevenDays)
        try select("简体中文", from: language)
        XCTAssertEqual(model.interfaceLanguage.choice, .simplifiedChinese)
        loginSettings.performClick(nil)
        XCTAssertEqual(fixture.login.openedSettings, 1)
        welcome.performClick(nil)
        XCTAssertTrue(model.welcomeGuide.isPresented)
        page.layoutSubtreeIfNeeded()
        let relaunch = try XCTUnwrap(page.generalDescendants(of: NSButton.self).first {
            $0.accessibilityLabel() == "Relaunch"
        })
        relaunch.performClick(nil)
        XCTAssertTrue(relaunched)

        model.trigger.isEnabled = previousEnabled
        model.showsStatusItem = true
        model.endedTaskRetention = .never
        model.interfaceLanguage.choice = .system
        fixture.login.status = .notRegistered
        model.launchAtLogin.refresh()
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(master.isOn, previousEnabled)
        XCTAssertEqual(status.state, .on)
        XCTAssertEqual(launch.state, .off)
        XCTAssertEqual(retention.accessibilityValue() as? String, "Never")
        XCTAssertTrue((language.accessibilityValue() as? String)?.hasPrefix("System (") == true)
        assertUnambiguousLayout(in: page)
        XCTAssertTrue(page.generalDescendants(of: NSSwitch.self).contains { $0 === launch })
        XCTAssertTrue(page.generalDescendants(of: SettingsCapsulePopUpButton.self).contains { $0 === language })
        withExtendedLifetime(window) {}
    }

    func testAppearanceRefreshesLaunchAtLogin() throws {
        let fixture = try makeGeneralPageFixture()
        fixture.login.status = .requiresApproval
        let page = GeneralSettingsPageView(model: fixture.model)
        let window = mount(page)
        XCTAssertEqual(fixture.login.refreshes, 1)
        withExtendedLifetime(window) {}
    }

    func testScrollToTopAndResizingContent() throws {
        let column = GeneralSettingsStack()
        let labels = (0..<12).map { HostLabel("Row \($0)", style: HostTextStyle(size: 22)) }
        for label in labels { column.addRow(label, after: 7) }
        let page = SettingsPageScrollView(page: .general, column: column, width: 640, top: 28, bottom: 28)
        let window = mount(page, size: NSSize(width: 620, height: 160))
        let scroll = try XCTUnwrap(page.generalDescendants(of: NSScrollView.self).first)
        let document = try XCTUnwrap(scroll.documentView)
        XCTAssertTrue(scroll.verticalScroller is HostScroller)
        XCTAssertEqual(scroll.scrollerStyle, .overlay)
        XCTAssertFalse(scroll.hasHorizontalScroller)
        XCTAssertTrue(scroll.autohidesScrollers)
        XCTAssertEqual(column.frame.width, 640)
        let firstHeight = document.frame.height
        page.scroll(toTop: labels[4])
        XCTAssertEqual(labels[4].convert(.zero, to: scroll.contentView).y,
                       scroll.contentView.bounds.minY, accuracy: 0.5)

        page.updateHostEnvironment { $0.textScale = 1.5 }
        page.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(document.frame.height, firstHeight)
        page.scroll(toTop: labels[5])
        XCTAssertEqual(labels[5].convert(.zero, to: scroll.contentView).y,
                       scroll.contentView.bounds.minY, accuracy: 0.5)
        withExtendedLifetime(window) {}
    }

    func testChangingTextSizeKeepsSystemFontsAndResizesHostFonts() throws {
        let fixture = try makeGeneralPageFixture(canRelaunch: true)
        fixture.model.interfaceLanguage.choice = .english
        let page = GeneralSettingsPageView(model: fixture.model)
        let window = mount(page)
        let labels = page.generalDescendants(of: HostLabel.self)
        let title = try XCTUnwrap(labels.first { $0.text == "Launch at Login" })
        let caption = try XCTUnwrap(labels.first { $0.attributedText?.string == "Relaunch Spinnet to use the new language." })
        let native = try XCTUnwrap(page.generalDescendants(of: PluginSheetButton.self).first)
        let originalHeight = title.size(forWidth: 0).height
        let captionHeight = caption.size(forWidth: 0).height
        let buttonFont = native.font
        page.updateHostEnvironment { $0.textScale = 1.5 }
        page.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(title.size(forWidth: 0).height, originalHeight)
        XCTAssertEqual(caption.size(forWidth: 0).height, captionHeight)
        XCTAssertEqual(native.font, buttonFont)
        assertUnambiguousLayout(in: page)
        withExtendedLifetime(window) {}
    }

    func testMenuBarTransitionTargetsAndReduceMotion() throws {
        let defaults = UserDefaults.standard
        let key = HostStyle.reduceMotionDefaultsKey
        let previous = defaults.object(forKey: key)
        defer { defaults.set(previous, forKey: key) }
        let preview = MenuBarPreviewView(showsStatusItem: false)
        let window = mount(preview, size: NSSize(width: 600, height: 28))
        let highlight = try XCTUnwrap(preview.generalDescendants(of: HostView.self).first?.layer)
        defaults.set(true, forKey: key)
        preview.showsStatusItem = true
        XCTAssertEqual(highlight.opacity, 1)
        XCTAssertEqual(highlight.affineTransform().a, 1, accuracy: 0.001)
        XCTAssertTrue(highlight.animationKeys()?.isEmpty ?? true)
        preview.showsStatusItem = false
        XCTAssertEqual(highlight.opacity, 0)
        XCTAssertEqual(highlight.affineTransform().a, 0.8, accuracy: 0.001)
        XCTAssertTrue(highlight.animationKeys()?.isEmpty ?? true)

        defaults.set(false, forKey: key)
        if !HostStyle.reduceMotion {
            window.orderFront(nil)
            defer { window.orderOut(nil) }
            preview.showsStatusItem = true
            let motion = try XCTUnwrap(highlight.animation(forKey: "opacity") as? CASpringAnimation)
            XCTAssertEqual(motion.stiffness, HostMotion.settle.caSpring.stiffness)
            preview.showsStatusItem = false
            XCTAssertTrue(highlight.animation(forKey: "opacity") is CASpringAnimation)
        }
    }

    #if DEBUG
    func testDeveloperReadsDiagnosticsOnAppearanceAndAfterAnAction() throws {
        let fixture = try makeGeneralPageFixture()
        var reads = 0
        let tools = makeGeneralDeveloperTools(onDiagnostics: { reads += 1 })
        fixture.model.developerTools = tools
        let page = GeneralSettingsPageView(model: fixture.model)
        XCTAssertEqual(reads, 0)
        let window = mount(page)
        XCTAssertEqual(reads, 1)
        let section = try XCTUnwrap(page.generalDescendants(of: DeveloperSettingsSectionView.self).first)
        let copy = try XCTUnwrap(section.generalDescendants(of: PluginSheetButton.self).first {
            $0.accessibilityLabel() == "Copy Log Stream Command"
        })
        copy.performClick(nil)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(reads, 2)
        XCTAssertTrue(section.generalDescendants(of: HostLabel.self)
            .contains { $0.attributedText?.string == "Log stream command copied" })
        assertUnambiguousLayout(in: section)
        withExtendedLifetime(window) {}
    }
    #endif

    private func assertUnambiguousLayout(in root: NSView, file: StaticString = #filePath, line: UInt = #line) {
        for view in root.generalDescendants(of: NSView.self) where !view.isHiddenOrHasHiddenAncestor {
            XCTAssertFalse(view.hasAmbiguousLayout, "\(type(of: view))", file: file, line: line)
        }
    }

    private func select(_ title: String, from button: SettingsCapsulePopUpButton) throws {
        let item = try XCTUnwrap(button.selectionMenu()?.item(withTitle: title))
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
    }

    private func mount(_ view: NSView, size: NSSize = NSSize(width: 1036, height: 736)) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        view.frame = NSRect(origin: .zero, size: size)
        window.contentView?.addSubview(view)
        view.layoutSubtreeIfNeeded()
        return window
    }
}

@MainActor
extension XCTestCase {
    func makeGeneralPageFixture(canRelaunch: Bool = false, relaunch: @escaping () -> Void = {}) throws -> GeneralPageFixture {
        let name = "GeneralSettingsPageTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let login = GeneralPageLoginItem()
        let language = InterfaceLanguageModel(defaults: defaults, canRelaunch: canRelaunch, relaunch: relaunch)
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current, defaults: defaults, loginItem: login,
                                        interfaceLanguage: language, accessibilityPermissionCheck: { false },
                                        mouseInputConflictCheck: { _, _ in [] }, trackpadConflictCheck: { _ in [] })
        return GeneralPageFixture(model: model, login: login)
    }

    #if DEBUG
    func makeGeneralDeveloperTools(onDiagnostics: @escaping () -> Void = {},
                                   reinstall: @escaping @Sendable () throws -> Void = {}) -> DeveloperTools {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return DeveloperTools(diagnostics: {
            onDiagnostics()
            return DeveloperDiagnostics(appPath: "/Applications/Spinnet.app", bundleIdentifier: "com.vulpsecula.Spinnet",
                                        version: "1.0.0", sourceRevision: "a1b2c3d", processIdentifier: 1, arguments: [],
                                        dataDirectory: "/Users/test/Library/Application Support/Spinnet",
                                        plugins: [], refused: [])
        }, dataDirectory: directory, showLifecycleTestWindow: {}, canRelaunch: false,
           pasteboard: NSPasteboard.withUniqueName(), reinstallBackgroundComponent: reinstall)
    }
    #endif
}

struct GeneralPageFixture {
    let model: SettingsWindowModel
    let login: GeneralPageLoginItem
}

final class GeneralPageLoginItem: LoginItemService {
    var status = LoginItemStatus.notRegistered
    var reject = false
    private(set) var refreshes = 0
    private(set) var openedSettings = 0

    func requestStatus(completion: @escaping (LoginItemStatus) -> Void) {
        refreshes += 1
        completion(status)
    }

    func register() throws {
        if reject { throw GeneralPageFixtureError() }
        status = .enabled
    }

    func unregister() throws { status = .notRegistered }
    func openSystemSettingsLoginItems() { openedSettings += 1 }
}

struct GeneralPageFixtureError: LocalizedError {
    var errorDescription: String? { "Permission was denied." }
}

extension NSView {
    func generalDescendants<View: NSView>(of type: View.Type) -> [View] {
        subviews.flatMap { child in
            ((child as? View).map { [$0] } ?? []) + child.generalDescendants(of: type)
        }
    }
}
