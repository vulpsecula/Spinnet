import AppKit
import SpinnetCore
import SpinnetTestSupport
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

@MainActor
final class MenuItemIconPanelTests: XCTestCase {
    private var changes: [(icon: MenuItemOwnIcon?, color: MenuItemIconColor?)] = []

    override class func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    private func panel(icon: MenuItemOwnIcon? = nil, color: MenuItemIconColor? = nil,
                       defaultIcon: MenuItemIcon = MenuItemIcon(symbolName: "music.note"),
                       offers: [MenuItemIcon.Offer] = []) -> MenuItemIconPanel {
        let panel = MenuItemIconPanel(
            state: MenuItemIconState(icon: icon, color: color, defaultIcon: defaultIcon, offers: offers),
            onChooseFile: {}, onChange: { self.changes.append(($0, $1)) }
        )
        let window = HostWindow(contentRect: NSRect(origin: .zero, size: panel.intrinsicContentSize), styleMask: [.borderless],
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = panel
        addTeardownBlock { @MainActor in window.close() }
        panel.layoutSubtreeIfNeeded()
        return panel
    }

    private func all<View: NSView>(_ type: View.Type, in view: NSView) -> [View] {
        guard !view.isHidden else { return [] }
        return (view as? View).map { [$0] } ?? view.subviews.flatMap { all(type, in: $0) }
    }

    private func button(_ name: String, in panel: NSView) throws -> NSButton {
        panel.layoutSubtreeIfNeeded()
        return try XCTUnwrap(all(NSButton.self, in: panel).first { $0.accessibilityLabel() == name || $0.title == name }, name)
    }

    private func grid(of panel: MenuItemIconPanel) throws -> MenuItemIconGrid {
        try XCTUnwrap(panel.subviews.compactMap { $0 as? MenuItemIconGrid }.first)
    }

    private func titles(of panel: MenuItemIconPanel) throws -> [String] {
        try XCTUnwrap(panel.subviews.compactMap { $0 as? CapsuleSegmentedControl }.first).titles
    }

    func testTheLucideLibraryIsWholeSmallAndDrawable() throws {
        let entries = LucideLibrary.entries()
        XCTAssertEqual(entries.count, 2212)
        XCTAssertEqual(Set(entries.map(\.icon.name)).count, entries.count)
        for entry in entries {
            XCTAssertNotNil(entry.icon.outline(size: 24), entry.icon.name)
            XCTAssertNotNil(MenuItemIconGroup(rawValue: entry.group), entry.icon.name)
            XCTAssertTrue(MenuItemOwnIcon.isLucideName(entry.icon.name), entry.icon.name)
        }
        let file = TestRepository.root.appendingPathComponent("Sources/SpinnetHost/Resources/LucideIcons.deflate")
        XCTAssertLessThan(try Data(contentsOf: file).count, 200_000)
        XCTAssertEqual(LucideLibrary.icon(named: "rocket"), entries.first { $0.icon.name == "rocket" }?.icon)
        XCTAssertNil(LucideLibrary.icon(named: "no-such-icon"))
        XCTAssertNil(MenuItemIcon(ownIcon: .lucide("no-such-icon")), "The default icon shows instead")
    }

    func testNoOfferedSymbolIsReservedForAppleProducts() throws {
        let list = URL(fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/symbol_restrictions.strings")
        guard let reserved = NSDictionary(contentsOf: list) as? [String: String] else { throw XCTSkip("This macOS has no list") }
        XCTAssertEqual(MenuItemIconPicker.catalog.map(\.name).filter { reserved[$0] != nil }, [])
        XCTAssertEqual(Set(MenuItemIconPicker.catalog.map(\.name)).count, MenuItemIconPicker.catalog.count)
        XCTAssertEqual(Set(MenuItemIconPicker.catalog.map(\.group)), Set(MenuItemIconGroup.allCases))
    }

    func testThePanelOpensOnThePageOfTheIcon() {
        let picture = MenuItemIcon(picture: .init(url: URL(fileURLWithPath: "/a.png"), darkURL: nil, isTemplate: false))
        XCTAssertEqual(panel().page, .lucide)
        XCTAssertEqual(panel(icon: "star").page, .symbols)
        XCTAssertEqual(panel(icon: .lucide("rocket")).page, .lucide)
        XCTAssertEqual(panel(icon: .picture(String(repeating: "a", count: 64) + ".png")).page, .images)
        XCTAssertEqual(panel(defaultIcon: picture).page, .lucide)
    }

    func testTheChosenIconIsOnViewAndOnlyCellsOnViewExist() throws {
        let panel = panel(icon: .lucide("zoom-out"))
        XCTAssertTrue(try button("zoom-out", in: panel).isAccessibilitySelected())
        XCTAssertLessThan(all(NSButton.self, in: try grid(of: panel)).count, 200)
    }

    func testSearchCountsBothSetsAndOffersTheOther() throws {
        let panel = panel()
        XCTAssertEqual(try titles(of: panel), ["Lucide", "SF Symbols", "Images"])
        panel.show(page: .symbols)
        panel.show(query: "time")
        let grid = try grid(of: panel)
        XCTAssertEqual(grid.sections.map(\.title), ["Matches for “time”"])
        XCTAssertEqual(try titles(of: panel)[1], "SF Symbols \(grid.sections[0].choices.count)")
        XCTAssertTrue(grid.sections[0].choices.contains { $0.name == "clock" }, "Found by what it shows")

        panel.show(query: "zodiac")
        XCTAssertEqual(try titles(of: panel)[1], "SF Symbols 0")
        XCTAssertTrue(grid.isHidden)
        let count = try XCTUnwrap(titles(of: panel)[0].split(separator: " ").last)
        try button("Show \(count) in Lucide", in: panel).performClick(nil)
        XCTAssertEqual(panel.page, .lucide)
        XCTAssertFalse(grid.isHidden)

        panel.show(query: "")
        XCTAssertEqual(try titles(of: panel), ["Lucide", "SF Symbols", "Images"])
    }

    func testAnIconStandsUprightInTheGrid() throws {
        let panel = panel(icon: .lucide("arrow-up"))
        let cell = try button("arrow-up", in: panel)
        let bitmap = try XCTUnwrap(cell.bitmapImageRepForCachingDisplay(in: cell.bounds))
        cell.cacheDisplay(in: cell.bounds, to: bitmap)
        func width(_ fraction: CGFloat) -> Int {
            let row = Int(CGFloat(bitmap.pixelsHigh) * fraction)
            let middle = bitmap.pixelsWide / 4..<bitmap.pixelsWide * 3 / 4
            return middle.filter { (bitmap.colorAt(x: $0, y: row)?.alphaComponent ?? 0) > 0.5 }.count
        }
        XCTAssertGreaterThan(width(0.44), width(0.6), "The arrow's head is above its shaft")
    }

    func testAGroupFiltersBothSets() throws {
        let panel = panel()
        panel.show(page: .symbols)
        panel.show(group: 1 + MenuItemIconGroup.allCases.firstIndex(of: .development)!)
        XCTAssertEqual(try grid(of: panel).sections.map(\.title), ["Development"])
        panel.show(page: .lucide)
        XCTAssertEqual(try grid(of: panel).sections.map(\.title), ["Development"])
    }

    func testAColourRecoloursTheIconsAndResetClearsBoth() throws {
        let panel = panel()
        let reset = try button("Reset Icon and Color", in: panel)
        XCTAssertFalse(reset.isEnabled)
        try button("Purple", in: panel).performClick(nil)
        XCTAssertEqual(try grid(of: panel).color, .purple)
        XCTAssertTrue(reset.isEnabled)
        try button("heart", in: panel).performClick(nil)
        XCTAssertEqual(changes.last?.icon, .lucide("heart"))
        XCTAssertEqual(changes.last?.color, .purple)
        reset.performClick(nil)
        XCTAssertNil(try XCTUnwrap(changes.last).icon)
        XCTAssertNil(try XCTUnwrap(changes.last).color)
        XCTAssertFalse(reset.isEnabled)
    }

    func testThePanelKeepsItsHeightAndHidesTheColoursOnTheImagesPage() throws {
        let panel = panel()
        let size = panel.intrinsicContentSize
        panel.show(page: .images)
        XCTAssertEqual(panel.intrinsicContentSize, size)
        XCTAssertTrue(try XCTUnwrap(panel.subviews.first { $0 is MenuItemIconColourRow }).isHidden)
        XCTAssertTrue(try XCTUnwrap(panel.subviews.first { $0 is SettingsCapsulePopUpButton }).isHidden)
    }

    func testTheKeyboardMovesThroughTheGridAndChooses() throws {
        let panel = panel()
        let grid = try grid(of: panel)
        XCTAssertTrue(try XCTUnwrap(panel.window).makeFirstResponder(grid.focusTarget))
        func press(_ key: Int, _ code: UInt16) throws {
            let text = String(UnicodeScalar(UInt32(key))!)
            grid.focusTarget.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.window!.windowNumber,
                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)))
        }
        try press(NSRightArrowFunctionKey, 124)
        try press(NSDownArrowFunctionKey, 125)
        try press(32, 49)
        XCTAssertEqual(changes.last?.icon, grid.sections[0].choices[9].icon)
        try press(NSEndFunctionKey, 119)
        try press(13, 36)
        XCTAssertEqual(changes.last?.icon, grid.sections.last?.choices.last?.icon)
        XCTAssertTrue(try button(try XCTUnwrap(grid.sections.last?.choices.last).name, in: panel).isAccessibilitySelected())
    }

    func testAnOfferedPictureIsCopiedUnlessItIsTheDefault() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IconPanel-\(UUID())")
        let previous = MenuItemIconPictures.current
        MenuItemIconPictures.current = MenuItemIconPictures(directory: folder)
        addTeardownBlock { @MainActor in
            MenuItemIconPictures.current = previous
            try? FileManager.default.removeItem(at: folder)
        }
        func finder(_ path: String) -> MenuItemIcon {
            MenuItemIcon(picture: .init(url: URL(fileURLWithPath: path), darkURL: nil, isTemplate: false, isFinderIcon: true))
        }
        let own = finder("/System/Library/CoreServices/Finder.app"), other = finder("/System/Applications/Calculator.app")
        let panel = panel(defaultIcon: own, offers: [.init(title: "Finder", icon: own), .init(title: "Calculator", icon: other)])
        panel.show(page: .images)
        XCTAssertTrue(try button("Finder", in: panel).isAccessibilitySelected())
        try button("Calculator", in: panel).performClick(nil)
        let name = try XCTUnwrap(changes.last?.icon?.pictureName)
        XCTAssertEqual(MenuItemIconPictures.current?.title(of: name), "Calculator")
        XCTAssertEqual(MenuItemIconPictures.current?.names, [name])
        try button("Finder", in: panel).performClick(nil)
        XCTAssertNil(try XCTUnwrap(changes.last).icon)
    }

    func testAColourTintsSingleColourIconsOnly() throws {
        XCTAssertEqual(MenuItemIcon(symbolName: "star").colored(.red).color, .red)
        let picture = MenuItemIcon(picture: .init(url: URL(fileURLWithPath: "/a.png"), darkURL: nil, isTemplate: false))
        XCTAssertNil(picture.colored(.red).color)
        let mark = MenuItemIcon(picture: .init(url: URL(fileURLWithPath: "/a.png"), darkURL: nil, isTemplate: true))
        XCTAssertEqual(mark.colored(.red).color, .red)
    }

    func testTheMenuDrawsALucideIconInItsColour() throws {
        let icon = try XCTUnwrap(MenuItemIcon(ownIcon: .lucide("square"))).colored(.green)
        var slots = try (0..<4).map { try MenuPictures.slot($0, app: false) }
        let item = try XCTUnwrap(slots[0].item)
        slots[0] = MenuSlotPresentation(configuration: slots[0].configuration, item: MenuItemPresentation(
            configuration: item.configuration, primaryAction: item.primaryAction, alternateActions: item.alternateActions, icon: icon))
        let view = RadialMenuView(slots: slots)
        view.appearance = NSAppearance(named: .aqua)
        let drawn = try XCTUnwrap(view.menuIcon(at: 0))
        XCTAssertEqual(drawn.lucide?.name, "square")
        XCTAssertEqual(drawn.color, HostStyle.rgb(0x5F9843))
        XCTAssertNotNil(view.menuIconImage(at: 0))
    }
}
