import AppKit
import Combine
import XCTest
@testable import SpinnetHost

/// Appearance is reachable on its own: these tests need a UserDefaults suite
/// and nothing else. Before it was split out, the same behaviour could only be
/// exercised by building a whole SettingsWindowModel, which drags in the
/// configuration editor, the Clipboard History Store, an Accessibility probe
/// and a mouse-conflict probe.
final class MenuAppearanceModelTests: XCTestCase {
    private var suiteName = ""
    private var defaults = UserDefaults.standard

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "SpinnetHostTests.Appearance.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testEditingAValuePersistsItAndReportsTheChange() {
        let model = MenuAppearanceModel(defaults: defaults)
        var reported: [MenuAppearanceConfiguration] = []
        model.onChange = { reported.append($0) }

        model.theme = MenuAppearanceConfiguration.Theme.dark.rawValue

        XCTAssertEqual(defaults.string(forKey: MenuAppearanceConfiguration.themeDefaultsKey),
                       MenuAppearanceConfiguration.Theme.dark.rawValue)
        XCTAssertEqual(reported.count, 1)
        XCTAssertEqual(reported.last?.theme, MenuAppearanceConfiguration.Theme.dark.rawValue)
        XCTAssertTrue(model.canUndo)
        XCTAssertFalse(model.canRedo)
    }

    func testUndoAndRedoRestoreTheSurroundingValues() {
        let model = MenuAppearanceModel(defaults: defaults)
        let original = model.theme
        model.theme = MenuAppearanceConfiguration.Theme.light.rawValue

        model.undo()
        XCTAssertEqual(model.theme, original)
        XCTAssertFalse(model.canUndo)
        XCTAssertTrue(model.canRedo)

        model.redo()
        XCTAssertEqual(model.theme, MenuAppearanceConfiguration.Theme.light.rawValue)
        XCTAssertTrue(model.canUndo)
        XCTAssertFalse(model.canRedo)
    }

    func testUndoAndRedoReportTheChangeOnce() {
        let model = MenuAppearanceModel(defaults: defaults)
        model.fontWeight = MenuAppearanceConfiguration.MenuFontWeight.bold.rawValue
        var reported: [MenuAppearanceConfiguration] = []
        model.onChange = { reported.append($0) }

        model.undo()
        XCTAssertEqual(reported.count, 1, "Restoring four values is one edit, not four")

        model.redo()
        XCTAssertEqual(reported.count, 2)
        XCTAssertEqual(reported.last?.fontWeight, MenuAppearanceConfiguration.MenuFontWeight.bold.rawValue)
    }

    /// A slider drag emits a continuous stream of sizes. The whole drag has to
    /// collapse into one undo entry, otherwise a single gesture floods the
    /// history and undo appears not to work.
    func testAMenuSizeAdjustmentSessionCollapsesIntoOneUndoEntry() {
        let model = MenuAppearanceModel(defaults: defaults)
        model.menuSize = MenuAppearanceConfiguration.Size.small.rawValue
        let beforeDrag = model.menuSize

        model.beginMenuSizeAdjustment()
        model.menuSize = MenuAppearanceConfiguration.Size.medium.rawValue
        model.menuSize = MenuAppearanceConfiguration.Size.large.rawValue
        model.menuSize = MenuAppearanceConfiguration.Size.medium.rawValue
        model.endMenuSizeAdjustment()

        XCTAssertEqual(model.menuSize, MenuAppearanceConfiguration.Size.medium.rawValue)

        model.undo()
        XCTAssertEqual(model.menuSize, beforeDrag,
                       "One undo returns to where the drag started, not to a value it passed through")
    }

    func testAMenuSizeAdjustmentEndingWhereItStartedRecordsNothing() {
        let model = MenuAppearanceModel(defaults: defaults)
        let original = model.menuSize

        model.beginMenuSizeAdjustment()
        model.menuSize = MenuAppearanceConfiguration.Size.large.rawValue
        model.menuSize = original
        model.endMenuSizeAdjustment()

        XCTAssertFalse(model.canUndo, "A drag returning to its origin is not an edit")
    }

    /// Every step of a drag was saved, reported and heard by the whole
    /// Settings window, some 40 ms of work for each.
    func testADragOnMenuSizeIsSavedAndReportedOnceAtItsEnd() {
        let model = MenuAppearanceModel(defaults: defaults)
        var changes = 0, reported: [String] = [], followed: [String] = []
        let subscriptions = [model.objectWillChange.sink { changes += 1 },
                             model.menuSizeDrags.sink { followed.append($0.menuSize) }]
        model.onChange = { reported.append($0.menuSize) }

        model.beginMenuSizeAdjustment()
        for size in ["110", "110", "120", "130"] { model.dragMenuSize(to: size) }
        XCTAssertEqual(followed, ["110", "120", "130"], "The same size again says nothing")
        XCTAssertEqual(model.draggedMenuSize, "130")
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(reported, [])
        XCTAssertEqual(defaults.string(forKey: MenuAppearanceConfiguration.menuSizeDefaultsKey), "Medium")

        model.endMenuSizeAdjustment()
        XCTAssertNil(model.draggedMenuSize)
        XCTAssertEqual(model.menuSize, "130")
        XCTAssertEqual(reported, ["130"])
        XCTAssertEqual(defaults.string(forKey: MenuAppearanceConfiguration.menuSizeDefaultsKey), "130")
        model.undo()
        XCTAssertEqual(model.menuSize, "Medium")
        XCTAssertFalse(model.canUndo)
        withExtendedLifetime(subscriptions) {}
    }

    func testADragBackToWhereItStartedLeavesTheMenuThere() {
        let model = MenuAppearanceModel(defaults: defaults)
        var followed: [String] = []
        let subscription = model.menuSizeDrags.sink { followed.append($0.menuSize) }
        model.beginMenuSizeAdjustment()
        model.dragMenuSize(to: "120")
        model.dragMenuSize(to: "Medium")
        model.endMenuSizeAdjustment()
        XCTAssertEqual(followed.last, "Medium")
        XCTAssertFalse(model.canUndo)
        withExtendedLifetime(subscription) {}
    }

    func testWritingTheSameValueRecordsNothing() {
        let model = MenuAppearanceModel(defaults: defaults)
        model.theme = model.theme
        XCTAssertFalse(model.canUndo)
    }

    func testResetReturnsToTheDefaultsAndStaysUndoable() {
        let model = MenuAppearanceModel(defaults: defaults)
        model.theme = MenuAppearanceConfiguration.Theme.dark.rawValue
        model.menuSize = MenuAppearanceConfiguration.Size.large.rawValue
        let edited = model.configuration

        model.reset()
        XCTAssertEqual(model.configuration, MenuAppearanceConfiguration.defaultConfiguration)

        model.undo()
        XCTAssertEqual(model.configuration, edited, "Reset is one entry, so undo restores both edits")
    }

    func testANewModelReadsTheValuesTheLastOnePersisted() {
        let first = MenuAppearanceModel(defaults: defaults)
        first.font = first.font
        first.theme = MenuAppearanceConfiguration.Theme.dark.rawValue

        let second = MenuAppearanceModel(defaults: defaults)
        XCTAssertEqual(second.theme, MenuAppearanceConfiguration.Theme.dark.rawValue)
        XCTAssertFalse(second.canUndo, "History does not survive a restart")
    }

    /// Menu Font Size is whole points at Medium, saved, undoable and reset
    /// with the rest; it scales every name drawn in the Menu Font.
    func testMenuFontSizeIsSavedUndoneAndResetAndScalesTheNames() {
        let model = MenuAppearanceModel(defaults: defaults)
        XCTAssertEqual(model.fontSize, "13")

        model.fontSize = "16"
        XCTAssertEqual(defaults.string(forKey: MenuAppearanceConfiguration.fontSizeDefaultsKey), "16")
        XCTAssertEqual(model.configuration.titleFont(ofSize: 13).pointSize, 16, accuracy: 0.01)
        XCTAssertEqual(MenuAppearanceModel(defaults: defaults).fontSize, "16", "A restart keeps the size")

        model.undo()
        XCTAssertEqual(model.fontSize, "13")
        model.redo()
        model.reset()
        XCTAssertEqual(model.fontSize, "13")
    }

    func testAnUnreadableOrOutOfRangeMenuFontSizeFallsBackOrClamps() {
        XCTAssertEqual(MenuAppearanceConfiguration(fontSize: "large").fontSize, "13")
        XCTAssertEqual(MenuAppearanceConfiguration(fontSize: "4").fontSize, "9")
        XCTAssertEqual(MenuAppearanceConfiguration(fontSize: "40").fontSize, "28")
        XCTAssertEqual(MenuAppearanceConfiguration(fontSize: "14.4").fontSize, "14")
        XCTAssertEqual(MenuAppearanceConfiguration(fontSize: "19").fontSize, "20", "Between sizes, the nearest larger one")
    }

    /// Spinnet's own Reduce Motion is saved at once and announced, and
    /// stays out of the Appearance history and Reset.
    func testReduceMotionIsSavedAnnouncedAndOutsideHistory() {
        let model = MenuAppearanceModel(defaults: defaults)
        XCTAssertFalse(model.reducesMotion)
        let announced = expectation(forNotification: HostStyle.reduceMotionDidChange, object: nil)

        model.reducesMotion = true

        wait(for: [announced], timeout: 1)
        XCTAssertTrue(defaults.bool(forKey: HostStyle.reduceMotionDefaultsKey))
        XCTAssertFalse(model.canUndo)
        model.reset()
        XCTAssertTrue(model.reducesMotion)
        XCTAssertTrue(MenuAppearanceModel(defaults: defaults).reducesMotion)
    }

    /// Text Size is one of the offered sizes, saved at once and kept out of
    /// the Appearance history and Reset.
    func testTextSizeIsAnOfferedSizeSavedOutsideHistory() {
        let model = MenuAppearanceModel(defaults: defaults)
        XCTAssertEqual(model.textScale, 1)
        model.textScale = 1.18
        XCTAssertEqual(model.textScale, 1.2, accuracy: 0.0001, "The nearest offered size")
        XCTAssertEqual(defaults.double(forKey: HostTextScale.defaultsKey), 1.2, accuracy: 0.0001)
        XCTAssertFalse(model.canUndo)
        model.reset()
        XCTAssertEqual(MenuAppearanceModel(defaults: defaults).textScale, 1.2, accuracy: 0.0001)
        XCTAssertEqual(HostTextScale.clamped(.nan), 1)
        XCTAssertEqual(HostTextScale.clamped(3), 1.5)
        XCTAssertEqual(HostTextStyle(size: 12, weight: .semibold).nsFont(scale: 1.5), NSFont.systemFont(ofSize: 18, weight: .semibold))
    }
}
