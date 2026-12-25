import Combine
import Foundation

/// Owns the Appearance shared by a Menu's Editor Mode and Runtime Mode: the
/// values themselves, their persistence in `UserDefaults`, and the undo history
/// over them.
///
/// Editing any value records one undo entry, except while a menu-size
/// adjustment session is open: a slider drag emits a continuous stream of
/// values that should collapse into a single entry, so the session brackets
/// them with `beginMenuSizeAdjustment()` and `endMenuSizeAdjustment()`. The
/// sizes on the way, `dragMenuSize(to:)`, reach only who follows
/// `menuSizeDrags`; the value itself, its saving and `onChange` wait for the
/// end.
///
/// `onChange` fires for every committed edit, including undo, redo and reset,
/// so a Menu presenting this Appearance can follow it without polling.
final class MenuAppearanceModel: ObservableObject {
    @Published var theme: String {
        willSet { recordWillChange() }
        didSet { commit(theme, forKey: MenuAppearanceConfiguration.themeDefaultsKey) }
    }
    @Published var menuSize: String {
        willSet { recordWillChange() }
        didSet { commit(menuSize, forKey: MenuAppearanceConfiguration.menuSizeDefaultsKey) }
    }
    @Published var menuItemNames: String {
        willSet { recordWillChange() }
        didSet { commit(menuItemNames, forKey: MenuAppearanceConfiguration.menuItemNamesDefaultsKey) }
    }
    @Published var font: String {
        willSet { recordWillChange() }
        didSet { commit(font, forKey: MenuAppearanceConfiguration.fontDefaultsKey) }
    }
    @Published var fontWeight: String {
        willSet { recordWillChange() }
        didSet { commit(fontWeight, forKey: MenuAppearanceConfiguration.fontWeightDefaultsKey) }
    }
    @Published var fontSize: String {
        willSet { recordWillChange() }
        didSet { commit(fontSize, forKey: MenuAppearanceConfiguration.fontSizeDefaultsKey) }
    }
    /// Text Size: the size of the Settings window's text, as a factor.
    /// Saved at once and kept out of the Appearance history and Reset, as
    /// it is how Settings reads rather than how the Menu looks.
    @Published var textScale: Double {
        didSet {
            let clamped = HostTextScale.clamped(textScale)
            guard clamped == textScale else { textScale = clamped; return }
            defaults.set(textScale, forKey: HostTextScale.defaultsKey)
        }
    }

    /// Spinnet's own Reduce Motion: the stage holds still and Spinnet's
    /// animations shorten, as with the system setting. Saved at once and
    /// kept out of the Appearance history and Reset, as an accessibility
    /// choice rather than a look.
    @Published var reducesMotion: Bool {
        didSet {
            guard reducesMotion != oldValue else { return }
            defaults.set(reducesMotion, forKey: HostStyle.reduceMotionDefaultsKey)
            NotificationCenter.default.post(name: HostStyle.reduceMotionDidChange, object: nil)
        }
    }

    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// Offers Undo after Reset, until the next change.
    var undoPresenter: HostUndoPresenter?
    private var resetOffer: HostUndoPresenter.Offer?
    /// Whether Reset has anything to put back.
    var canReset: Bool { configuration != MenuAppearanceConfiguration.defaultConfiguration }

    var onChange: ((MenuAppearanceConfiguration) -> Void)?

    var configuration: MenuAppearanceConfiguration { configuration(menuSize: menuSize) }

    private func configuration(menuSize: String) -> MenuAppearanceConfiguration {
        MenuAppearanceConfiguration(
            theme: theme,
            menuSize: menuSize,
            menuItemNames: menuItemNames,
            font: font,
            fontWeight: fontWeight,
            fontSize: fontSize
        )
    }

    private struct HistoryEntry {
        let before: MenuAppearanceConfiguration
        let after: MenuAppearanceConfiguration
    }

    private let defaults: UserDefaults
    private var undoHistory: [HistoryEntry] = []
    private var redoHistory: [HistoryEntry] = []
    private var applyingHistory = false
    private var suppressNotifications = false
    private var lastBeforeMutation: MenuAppearanceConfiguration?
    private var menuSizeAdjustmentBefore: MenuAppearanceConfiguration?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = MenuAppearanceConfiguration(defaults: defaults)
        saved.save(to: defaults)
        theme = saved.theme
        menuSize = saved.menuSize
        menuItemNames = saved.menuItemNames
        font = saved.font
        fontWeight = saved.fontWeight
        fontSize = saved.fontSize
        textScale = HostTextScale.clamped(defaults.object(forKey: HostTextScale.defaultsKey) as? Double ?? 1)
        reducesMotion = defaults.bool(forKey: HostStyle.reduceMotionDefaultsKey)
    }

    // MARK: Menu size adjustment session

    /// The Appearance with each size a drag passes through, and with the one
    /// it ends at.
    let menuSizeDrags = PassthroughSubject<MenuAppearanceConfiguration, Never>()
    /// The size under the pointer during a drag.
    private(set) var draggedMenuSize: String?

    func dragMenuSize(to value: String) {
        guard menuSizeAdjustmentBefore != nil else { return menuSize = value }
        guard value != draggedMenuSize ?? menuSize else { return }
        draggedMenuSize = value
        menuSizeDrags.send(configuration(menuSize: value))
    }

    func beginMenuSizeAdjustment() {
        guard !applyingHistory, menuSizeAdjustmentBefore == nil else { return }
        menuSizeAdjustmentBefore = configuration
        lastBeforeMutation = nil
    }

    func endMenuSizeAdjustment() {
        guard let before = menuSizeAdjustmentBefore else { return }
        if let dragged = draggedMenuSize {
            draggedMenuSize = nil
            if menuSize != dragged { menuSize = dragged }
            menuSizeDrags.send(configuration)
        }
        menuSizeAdjustmentBefore = nil
        appendHistory(before: before, after: configuration)
    }

    // MARK: History

    func undo() {
        guard let entry = undoHistory.popLast() else { return }
        redoHistory.append(entry)
        apply(entry.before)
        refreshHistoryState()
    }

    func redo() {
        guard let entry = redoHistory.popLast() else { return }
        undoHistory.append(entry)
        apply(entry.after)
        refreshHistoryState()
    }

    func reset() {
        let before = configuration
        let after = MenuAppearanceConfiguration.defaultConfiguration
        guard before != after else { return }
        apply(after)
        appendHistory(before: before, after: after)
        resetOffer = undoPresenter?.offer(localized("Appearance reset"), HostUndoSteps(undo: { [weak self] in self?.undo() }))
    }

    // MARK: Internals

    private func commit(_ value: String, forKey key: String) {
        defaults.set(value, forKey: key)
        recordDidChange()
        if !suppressNotifications { onChange?(configuration) }
    }

    private func recordWillChange() {
        guard !applyingHistory, menuSizeAdjustmentBefore == nil else { return }
        lastBeforeMutation = configuration
    }

    private func recordDidChange() {
        guard !applyingHistory,
              menuSizeAdjustmentBefore == nil,
              let before = lastBeforeMutation,
              before != configuration else {
            lastBeforeMutation = nil
            return
        }
        lastBeforeMutation = nil
        appendHistory(before: before, after: configuration)
    }

    private func appendHistory(before: MenuAppearanceConfiguration, after: MenuAppearanceConfiguration) {
        guard before != after else { return }
        undoHistory.append(HistoryEntry(before: before, after: after))
        redoHistory.removeAll()
        refreshHistoryState()
    }

    private func refreshHistoryState() {
        undoPresenter?.end(resetOffer)
        resetOffer = nil
        canUndo = !undoHistory.isEmpty
        canRedo = !redoHistory.isEmpty
    }

    /// Writes all the values as one edit: history recording and per-value
    /// notifications stay suppressed so the batch produces a single `onChange`.
    private func apply(_ appearance: MenuAppearanceConfiguration) {
        suppressNotifications = true
        applyingHistory = true
        theme = appearance.theme
        menuSize = appearance.menuSize
        menuItemNames = appearance.menuItemNames
        font = appearance.font
        fontWeight = appearance.fontWeight
        fontSize = appearance.fontSize
        applyingHistory = false
        suppressNotifications = false
        lastBeforeMutation = nil
        onChange?(appearance)
    }
}
