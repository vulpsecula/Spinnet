import XCTest
@testable import SpinnetHost

/// The Menu Trigger is reachable on its own: a UserDefaults suite and a stub
/// conflict check are the whole fixture. Conflict detection is injected, so
/// these tests never touch the real Accessibility-backed detector.
final class MenuTriggerModelTests: XCTestCase {
    private var suiteName = ""
    private var defaults = UserDefaults.standard

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "SpinnetHostTests.Trigger.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func conflict(_ name: String) -> MouseInputConflict {
        MouseInputConflict(id: "com.example.\(name)", applicationName: name,
                           guidance: "Remove that button's assignments in \(name).")
    }

    func testEditingTheTriggerPersistsItAndReportsTheChange() {
        let model = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] })
        var reported: [MenuTriggerConfiguration] = []
        model.onChange = { reported.append($0) }

        model.mouseButton = 4

        XCTAssertEqual(reported.count, 1)
        XCTAssertEqual(reported.last?.mouseButton, 4)
        XCTAssertEqual(MenuTriggerConfiguration(defaults: defaults).mouseButton, 4,
                       "The edit is durable before the callback returns")
    }

    func testEveryTriggerValueReportsAChange() {
        var checkedDelays: [TimeInterval] = []
        var trackpadChecks: [MenuTriggerConfiguration] = []
        let model = MenuTriggerModel(defaults: defaults, conflictCheck: { _, delay in
            checkedDelays.append(delay)
            return []
        }, trackpadConflictCheck: {
            trackpadChecks.append($0)
            return []
        })
        trackpadChecks.removeAll()
        checkedDelays.removeAll()
        var reported: [MenuTriggerConfiguration] = []
        model.onChange = { reported.append($0) }

        model.mouseButton = 3
        model.mouseClickDragEnabled.toggle()
        model.trackpadClickDragEnabled.toggle()
        model.mouseOpeningDelay = 0.2
        model.keyboardOpeningDelay = 0.4
        model.keyboardShortcut = MenuKeyboardShortcut(keyCode: 35, modifiers: 0, displayValue: "P")

        XCTAssertEqual(reported.count, 6)
        XCTAssertEqual(checkedDelays, reported.map(\.mouseOpeningDelay))
        XCTAssertEqual(trackpadChecks, reported)
        XCTAssertEqual(reported.last?.keyboardShortcut?.keyCode, 35)
    }

    /// Conflicts follow the chosen button, so changing the button has to
    /// re-run detection rather than leave the previous button's verdict on screen.
    func testChangingTheButtonRedetectsConflicts() {
        var probed: [Int] = []
        let model = MenuTriggerModel(defaults: defaults, conflictCheck: { button, _ in
            probed.append(button)
            return button == 4 ? [self.conflict("Rival")] : []
        })

        XCTAssertTrue(model.mouseInputConflicts.isEmpty, "The saved default button is clear in this fixture")

        model.mouseButton = 4
        XCTAssertEqual(model.mouseInputConflicts.map(\.applicationName), ["Rival"])

        model.mouseButton = 3
        XCTAssertTrue(model.mouseInputConflicts.isEmpty)
        XCTAssertEqual(probed.suffix(2), [4, 3])
    }

    /// Another utility can claim the button while Settings sits open, so
    /// detection must be repeatable without touching the trigger.
    func testConflictsRefreshWithoutChangingTheTrigger() {
        var claimed = false
        let model = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in
            claimed ? [self.conflict("Latecomer")] : []
        })
        let button = model.mouseButton
        XCTAssertTrue(model.mouseInputConflicts.isEmpty)

        claimed = true
        model.refreshConflicts()

        XCTAssertEqual(model.mouseInputConflicts.map(\.applicationName), ["Latecomer"])
        XCTAssertEqual(model.mouseButton, button, "Refreshing detection is not an edit")
    }

    func testANewModelReadsTheTriggerTheLastOnePersisted() {
        let first = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] })
        first.mouseButton = 5
        first.mouseClickDragEnabled = true
        first.trackpadClickDragEnabled = false
        first.mouseOpeningDelay = 0.2
        first.keyboardOpeningDelay = 0.4

        var checkedDelays: [TimeInterval] = []
        let second = MenuTriggerModel(defaults: defaults, conflictCheck: { _, delay in
            checkedDelays.append(delay)
            return []
        })
        XCTAssertEqual(checkedDelays, [0.2])
        XCTAssertEqual(second.mouseButton, 5)
        XCTAssertTrue(second.mouseClickDragEnabled)
        XCTAssertFalse(second.trackpadClickDragEnabled)
        XCTAssertEqual(second.mouseOpeningDelay, 0.2)
        XCTAssertEqual(second.keyboardOpeningDelay, 0.4)
    }

    func testLegacyTriggerSettingsLoadForBothTriggersAndSaveUnderTheNewKeys() {
        defaults.set(true, forKey: "trigger.click-drag-enabled")
        defaults.set(0.35, forKey: "trigger.opening-delay")

        let model = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] })
        XCTAssertTrue(model.mouseClickDragEnabled)
        XCTAssertTrue(model.trackpadClickDragEnabled)
        XCTAssertEqual(model.mouseOpeningDelay, 0.35)
        XCTAssertEqual(model.keyboardOpeningDelay, 0.35)

        model.configuration.save(to: defaults)
        XCTAssertNil(defaults.object(forKey: "trigger.click-drag-enabled"))
        XCTAssertNil(defaults.object(forKey: "trigger.opening-delay"))
        XCTAssertTrue(defaults.bool(forKey: "trigger.mouse-click-drag-enabled"))
        XCTAssertTrue(defaults.bool(forKey: "trigger.trackpad-click-drag-enabled"))
        XCTAssertEqual(defaults.double(forKey: "trigger.mouse-opening-delay"), 0.35)
        XCTAssertEqual(defaults.double(forKey: "trigger.keyboard-opening-delay"), 0.35)
    }

    func testEachNewKeyTakesPrecedenceOverItsLegacyValue() {
        defaults.set(true, forKey: "trigger.click-drag-enabled")
        defaults.set(0.35, forKey: "trigger.opening-delay")
        defaults.set(false, forKey: "trigger.mouse-click-drag-enabled")
        defaults.set(0, forKey: "trigger.keyboard-opening-delay")

        let first = MenuTriggerConfiguration(defaults: defaults)
        XCTAssertFalse(first.mouseClickDragEnabled)
        XCTAssertTrue(first.trackpadClickDragEnabled)
        XCTAssertEqual(first.mouseOpeningDelay, 0.35)
        XCTAssertEqual(first.keyboardOpeningDelay, 0)

        defaults.removeObject(forKey: "trigger.mouse-click-drag-enabled")
        defaults.removeObject(forKey: "trigger.keyboard-opening-delay")
        defaults.set(false, forKey: "trigger.trackpad-click-drag-enabled")
        defaults.set(0, forKey: "trigger.mouse-opening-delay")

        let second = MenuTriggerConfiguration(defaults: defaults)
        XCTAssertTrue(second.mouseClickDragEnabled)
        XCTAssertFalse(second.trackpadClickDragEnabled)
        XCTAssertEqual(second.mouseOpeningDelay, 0)
        XCTAssertEqual(second.keyboardOpeningDelay, 0.35)
    }

    /// The master switch at the top of the Menu page. Spinnet starts enabled,
    /// and turning it off is remembered and reported so the Host can stop
    /// listening for its triggers.
    func testTheMasterSwitchStartsOnPersistsAndReportsChanges() {
        let model = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] })
        XCTAssertTrue(model.isEnabled)
        var reported: [Bool] = []
        model.onEnabledChange = { reported.append($0) }

        model.isEnabled = false
        XCTAssertEqual(reported, [false])
        XCTAssertFalse(MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] }).isEnabled)

        model.isEnabled = true
        XCTAssertEqual(reported, [false, true])
        XCTAssertTrue(MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] }).isEnabled)
    }

    /// Switching off is not a trigger edit: the saved trigger is untouched, so
    /// switching back on restores exactly what the user configured.
    func testTheMasterSwitchLeavesTheTriggerConfigurationAlone() {
        let model = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] })
        model.mouseButton = 4
        var triggerChanges = 0
        model.onChange = { _ in triggerChanges += 1 }
        model.isEnabled = false
        XCTAssertEqual(triggerChanges, 0)
        XCTAssertEqual(MenuTriggerConfiguration(defaults: defaults).mouseButton, 4)
    }

    /// The Menu opening delay: zero by default, meaning the Menu opens on
    /// the press as it always has; any edit is clamped to the offered range,
    /// saved, and reported so the running trigger applies it at once.
    func testTheOpeningDelaysDefaultToZeroAreBoundedPersistAndReportChanges() {
        let model = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] })
        XCTAssertEqual(model.mouseOpeningDelay, 0)
        XCTAssertEqual(model.keyboardOpeningDelay, 0)
        var reported: [MenuTriggerConfiguration] = []
        model.onChange = { reported.append($0) }

        model.mouseOpeningDelay = 0.3
        model.keyboardOpeningDelay = 0.6
        XCTAssertEqual(reported.map(\.mouseOpeningDelay), [0.3, 0.3])
        XCTAssertEqual(reported.map(\.keyboardOpeningDelay), [0, 0.6])
        XCTAssertEqual(MenuTriggerConfiguration(defaults: defaults).mouseOpeningDelay, 0.3)
        XCTAssertEqual(MenuTriggerConfiguration(defaults: defaults).keyboardOpeningDelay, 0.6)

        model.mouseOpeningDelay = 5
        model.keyboardOpeningDelay = -1
        XCTAssertEqual(model.mouseOpeningDelay, 1)
        XCTAssertEqual(model.keyboardOpeningDelay, 0)
        model.mouseOpeningDelay = -1
        model.keyboardOpeningDelay = 5
        XCTAssertEqual(model.mouseOpeningDelay, 0)
        XCTAssertEqual(model.keyboardOpeningDelay, 1)
        XCTAssertEqual(MenuTriggerConfiguration.openingDelayRange, 0...1)
    }
}
