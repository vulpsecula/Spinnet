import AppKit
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

final class MenuCurrentAppHubTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    private static let safari = CurrentApp(
        identity: RunningAppIdentity(processIdentifier: 43, bundleIdentifier: "com.apple.Safari",
                                     launchDate: Date(timeIntervalSince1970: 1), name: "Safari"),
        bundleURL: nil)
    private static let finder = CurrentApp(
        identity: RunningAppIdentity(processIdentifier: 45, bundleIdentifier: "com.apple.finder",
                                     launchDate: Date(timeIntervalSince1970: 2), name: "Finder"),
        bundleURL: nil)

    private static func redIcon() -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
            rect.fill()
            return true
        }
    }

    private func isRed(atCentreOf view: NSView) throws -> Bool {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        let colour = try XCTUnwrap(bitmap.colorAt(x: Int(view.bounds.midX * scale), y: Int(view.bounds.midY * scale))?
            .usingColorSpace(.sRGB))
        return colour.redComponent > 0.9 && colour.greenComponent < 0.2 && colour.blueComponent < 0.2
    }

    private static func immediateIcons(_ loads: @escaping (CurrentApp, Int) -> NSImage? = { _, _ in redIcon() }) -> CurrentAppIcons {
        CurrentAppIcons(environment: .init(load: loads, background: { $0() }, main: { $0() }))
    }

    func testTheCurrentAppsIconFitsTheCentreAtEveryMenuSizeAndTheme() throws {
        let sizes = MenuAppearanceConfiguration.menuSizeOptions + ["50", "150"]
        for size in sizes {
            for theme in MenuAppearanceConfiguration.themeOptions {
                for slotCount in [1, 6, 12] {
                    let view = RadialMenuView(slots: Array(repeating: .empty, count: slotCount))
                    view.applyAppearance(MenuAppearanceConfiguration(theme: theme, menuSize: size))
                    view.showCurrentApp(Self.safari, icon: Self.redIcon())
                    let context = "\(size) \(theme) \(slotCount)"

                    let icon = try XCTUnwrap(view.hubIconRect, context)
                    let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
                    let hub = view.hubRadius
                    XCTAssertEqual(icon.midX, centre.x, accuracy: 0.5, context)
                    XCTAssertEqual(icon.midY, centre.y, accuracy: 0.5, context)
                    XCTAssertEqual(icon.width, icon.height, context)
                    XCTAssertEqual(icon.width, (1.4 * hub).rounded(.down), accuracy: 0.5, "fills the cap: \(context)")
                    XCTAssertLessThan(icon.width, hub * 2, "fits the cap: \(context)")
                    XCTAssertGreaterThan(hub, view.geometryLayout.innerRadius, "the cap covers the keys' inner edge: \(context)")
                    XCTAssertTrue(try isRed(atCentreOf: view), "draws the icon: \(context)")
                }
            }
        }
    }

    func testResizingTheHubMovesSlotCentresAndHitTargetsWithoutResizingTheMenu() throws {
        let view = RadialMenuView(slots: Array(repeating: .empty, count: 8))
        view.showCurrentApp(Self.safari, icon: Self.redIcon())
        for size in [60.0, 100, 125, 140] {
            let appearance = MenuAppearanceConfiguration(menuSize: "Large", hubSize: size)
            XCTAssertEqual(appearance.atMediumSize.hubSize, size)
            view.applyAppearance(appearance)
            let hub = 63 * size / 100
            XCTAssertEqual(view.geometryLayout.outerRadius, 213 * 1.5, accuracy: 0.01)
            XCTAssertEqual(view.hubRadius, hub * 1.5, accuracy: 0.01)
            XCTAssertEqual(view.geometryLayout.itemCenterRadius, (148 + (hub - 63) / 2) * 1.5, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(view.hubIconRect).width, floor(view.hubRadius * 1.4))
            let edge = CGPoint(x: view.bounds.midX + view.hubRadius, y: view.bounds.midY)
            XCTAssertFalse(view.containsRuntimeAction(at: CGPoint(x: edge.x - 1, y: edge.y)))
            XCTAssertTrue(view.containsRuntimeAction(at: CGPoint(x: edge.x + 8, y: edge.y)))
        }
    }

    func testTheCentreNamesTheCurrentAppToVoiceOver() {
        let view = RadialMenuView(slots: [.empty, .empty])
        XCTAssertEqual(view.accessibilityLabel(), "Spinnet Menu")
        view.showCurrentApp(Self.safari, icon: Self.redIcon())
        XCTAssertEqual(view.accessibilityLabel(), "Spinnet Menu for Safari")
        view.showCurrentApp(Self.finder, icon: nil)
        XCTAssertEqual(view.accessibilityLabel(), "Spinnet Menu for Finder")
        view.showCurrentApp(nil, icon: nil)
        XCTAssertEqual(view.accessibilityLabel(), "Spinnet Menu")
    }

    func testWithoutACurrentAppTheCentreKeepsSpinnet() throws {
        let view = RadialMenuView(slots: [.empty, .empty, .empty])
        view.showCurrentApp(Self.safari, icon: Self.redIcon())
        view.showCurrentApp(nil, icon: nil)
        XCTAssertNil(view.hubIconRect)
        XCTAssertTrue(view.hubShowsSpinnet)
        XCTAssertNil(view.hubLabel)
        XCTAssertFalse(try isRed(atCentreOf: view))
    }

    func testEditorModeKeepsSpinnetInTheCentre() throws {
        let view = RadialMenuView(slots: [.empty, .empty, .empty], mode: .editor)
        view.showCurrentApp(Self.safari, icon: Self.redIcon())
        XCTAssertNil(view.hubIconRect)
        XCTAssertTrue(view.hubShowsSpinnet)
        XCTAssertEqual(view.accessibilityLabel(), "Editor Mode Menu")
        XCTAssertFalse(try isRed(atCentreOf: view))
    }

    func testEditorModeShowsTheEditedAppsIconAndDefaultKeepsSpinnet() throws {
        let view = RadialMenuView(slots: [.empty, .empty, .empty], mode: .editor)

        view.showEditorCentre(MenuEditorCentre(appName: "Safari", appIcon: Self.redIcon()))
        XCTAssertNotNil(view.hubIconRect)
        XCTAssertNil(view.hubLabel)
        XCTAssertEqual(view.accessibilityLabel(), "Editor Mode Menu for Safari")
        XCTAssertTrue(try isRed(atCentreOf: view))

        view.showEditorCentre(MenuEditorCentre(appName: "Finder", appIcon: nil))
        XCTAssertNil(view.hubIconRect)
        XCTAssertEqual(view.hubLabel, "Finder")

        view.showEditorCentre(.defaultMenu)
        XCTAssertNil(view.hubIconRect)
        XCTAssertNil(view.hubLabel)
        XCTAssertTrue(view.hubShowsSpinnet)
        XCTAssertEqual(view.accessibilityLabel(), "Editor Mode Menu")
        XCTAssertFalse(try isRed(atCentreOf: view))
    }

    func testALongEditedAppNameIsTruncatedToTheHub() throws {
        let editor = RadialMenuView(slots: [.empty, .empty, .empty], mode: .editor)
        editor.applyAppearance(MenuAppearanceConfiguration(menuSize: "50"))
        editor.showEditorCentre(MenuEditorCentre(appName: String(repeating: "Very Long App Name ", count: 4), appIcon: nil))
        XCTAssertEqual(editor.hubLabelTruncates, true)
    }

    func testEachInvocationShowsItsCurrentAppAndAPressInTheCentreStillCloses() throws {
        let menu = MenuPresentationController(items: [.empty, .empty, .empty], icons: Self.immediateIcons())
        defer { menu.dismiss() }
        let screen = try XCTUnwrap(NSScreen.main)
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)

        menu.open(at: point, currentApp: Self.safari)
        XCTAssertEqual(menu.hubSnapshot, .init(appName: "Safari", showsIcon: true, showsSpinnet: false))
        let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
        try press(at: NSPoint(x: panel.frame.width / 2, y: panel.frame.height / 2), in: panel)
        XCTAssertFalse(menu.isOpen)

        menu.open(at: point, currentApp: nil)
        XCTAssertEqual(menu.hubSnapshot, .init(appName: nil, showsIcon: false, showsSpinnet: true))
    }

    func testAnUncachedIconNeverDelaysTheMenuAndALateOneGoesOnlyToItsApp() throws {
        var background: [() -> Void] = []
        let icons = CurrentAppIcons(environment: .init(load: { _, _ in Self.redIcon() },
                                                       background: { background.append($0) }, main: { $0() }))
        let menu = MenuPresentationController(items: [.empty, .empty], icons: icons)
        defer { menu.dismiss() }
        let screen = try XCTUnwrap(NSScreen.main)
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)

        menu.open(at: point, currentApp: Self.safari)
        XCTAssertTrue(menu.isOpen)
        XCTAssertEqual(menu.hubSnapshot, .init(appName: "Safari", showsIcon: false, showsSpinnet: true),
                       "The centre is never blank while the icon is read")
        background.removeFirst()()
        XCTAssertEqual(menu.hubSnapshot, .init(appName: "Safari", showsIcon: true, showsSpinnet: false))

        menu.dismiss()
        menu.open(at: point, currentApp: Self.finder)
        menu.dismiss()
        menu.open(at: point, currentApp: nil)
        background.removeFirst()()
        XCTAssertEqual(menu.hubSnapshot, .init(appName: nil, showsIcon: false, showsSpinnet: true))
    }

    func testAnAppWithoutAnIconKeepsSpinnetInTheCentre() throws {
        var reads = 0
        let menu = MenuPresentationController(items: [.empty, .empty], icons: Self.immediateIcons { _, _ in
            reads += 1
            return nil
        })
        defer { menu.dismiss() }
        let screen = try XCTUnwrap(NSScreen.main)
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)

        menu.open(at: point, currentApp: Self.safari)
        XCTAssertEqual(menu.hubSnapshot, .init(appName: "Safari", showsIcon: false, showsSpinnet: true))
        menu.dismiss()
        menu.open(at: point, currentApp: Self.safari)
        XCTAssertEqual(menu.hubSnapshot, .init(appName: "Safari", showsIcon: false, showsSpinnet: true))
        XCTAssertEqual(reads, 1)
    }

    func testTheIconIsReadAtTheCentresPixelSize() throws {
        var sides: [Int] = []
        let menu = MenuPresentationController(items: [.empty, .empty], icons: Self.immediateIcons { _, side in
            sides.append(side)
            return Self.redIcon()
        })
        defer { menu.dismiss() }
        let screen = try XCTUnwrap(NSScreen.main)
        menu.open(at: CGPoint(x: screen.frame.midX, y: screen.frame.midY), currentApp: Self.safari)
        let view = RadialMenuView(slots: [.empty, .empty])
        let side = try XCTUnwrap(view.hubIconSide)
        XCTAssertEqual(sides, [Int((side * screen.backingScaleFactor).rounded(.up))])
    }

    func testTheCentreIsAnAccessibilityElementNamingTheCurrentApp() throws {
        let view = RadialMenuView(slots: [.empty, .empty, .empty])
        func centre() throws -> NSAccessibilityElement {
            let elements = (view.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
            XCTAssertEqual(elements.count, 1)
            return try XCTUnwrap(elements.first)
        }
        XCTAssertEqual(try centre().accessibilityLabel(), "Spinnet")

        view.showCurrentApp(Self.safari, icon: nil)
        XCTAssertEqual(try centre().accessibilityLabel(), "Safari")
        XCTAssertEqual(try centre().accessibilityRole(), .staticText)

        view.showCurrentApp(Self.safari, icon: Self.redIcon())
        XCTAssertEqual(try centre().accessibilityLabel(), "Safari")
        XCTAssertEqual(try centre().accessibilityRole(), .image)
        let frame = try centre().accessibilityFrameInParentSpace()
        let icon = try XCTUnwrap(view.hubIconRect)
        XCTAssertTrue(frame.contains(icon), "\(frame) covers the drawn icon \(icon)")
        XCTAssertEqual(frame.midX, view.bounds.midX, accuracy: 0.5)
        XCTAssertEqual(frame.midY, view.bounds.midY, accuracy: 0.5)
        XCTAssertEqual(view.accessibilityLabel(), "Spinnet Menu for Safari")

        view.showCurrentApp(nil, icon: nil)
        XCTAssertEqual(try centre().accessibilityLabel(), "Spinnet")

        let editor = RadialMenuView(slots: [.empty, .empty, .empty], mode: .editor)
        XCTAssertFalse((editor.accessibilityChildren() ?? []).contains { $0 is NSAccessibilityElement })
    }

    private func press(at point: NSPoint, in window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        NSApp.postEvent(event, atStart: false)
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline,
              let next = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
            NSApp.sendEvent(next)
            if next.type == .leftMouseDown { break }
        }
    }
}
