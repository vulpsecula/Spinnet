import Combine
import Foundation

/// During a Menu or Hub drag the sizes on the way reach only `menuSizeDrags`. The
/// value itself, its saving, its one undo entry and `onChange` wait for
/// `endMenuSizeAdjustment()`.
final class MenuAppearanceModel: ObservableObject {
    @Published var theme: String {
        willSet { recordWillChange() }
        didSet { commit(theme, forKey: MenuAppearanceConfiguration.themeDefaultsKey) }
    }
    @Published var menuSize: String {
        willSet { recordWillChange() }
        didSet { commit(menuSize, forKey: MenuAppearanceConfiguration.menuSizeDefaultsKey) }
    }
    @Published private(set) var hubSize: Double {
        willSet { recordWillChange() }
        didSet { commit(hubSize, forKey: MenuAppearanceConfiguration.hubSizeDefaultsKey) }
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
    @Published var textScale: Double {
        didSet {
            let clamped = HostTextScale.clamped(textScale)
            guard clamped == textScale else { textScale = clamped; return }
            defaults.set(textScale, forKey: HostTextScale.defaultsKey)
        }
    }

    @Published var reducesMotion: Bool {
        didSet {
            guard reducesMotion != oldValue else { return }
            defaults.set(reducesMotion, forKey: HostStyle.reduceMotionDefaultsKey)
            NotificationCenter.default.post(name: HostStyle.reduceMotionDidChange, object: nil)
        }
    }

    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    var undoPresenter: HostUndoPresenter?
    private var resetOffer: HostUndoPresenter.Offer?
    var canReset: Bool { configuration != MenuAppearanceConfiguration.defaultConfiguration }

    var onChange: ((MenuAppearanceConfiguration) -> Void)?

    var configuration: MenuAppearanceConfiguration { configuration(menuSize: menuSize, hubSize: hubSize) }

    private func configuration(menuSize: String, hubSize: Double) -> MenuAppearanceConfiguration {
        MenuAppearanceConfiguration(
            theme: theme,
            menuSize: menuSize,
            hubSize: hubSize,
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
        hubSize = saved.hubSize
        menuItemNames = saved.menuItemNames
        font = saved.font
        fontWeight = saved.fontWeight
        fontSize = saved.fontSize
        textScale = HostTextScale.clamped(defaults.object(forKey: HostTextScale.defaultsKey) as? Double ?? 1)
        reducesMotion = defaults.bool(forKey: HostStyle.reduceMotionDefaultsKey)
    }

    let menuSizeDrags = PassthroughSubject<MenuAppearanceConfiguration, Never>()
    private(set) var draggedMenuSize: String?
    private(set) var draggedHubSize: Double?

    func dragMenuSize(to value: String) {
        guard menuSizeAdjustmentBefore != nil else {
            if !MenuAppearanceConfiguration.isSameMenuSize(menuSize, value) { menuSize = value }
            return
        }
        guard value != draggedMenuSize ?? menuSize else { return }
        draggedMenuSize = value
        menuSizeDrags.send(configuration(menuSize: value, hubSize: hubSize))
    }

    func dragHubSize(to percentage: Double) {
        let value = MenuAppearanceConfiguration.normalizedHubSize(percentage)
        guard value != draggedHubSize ?? hubSize else { return }
        guard menuSizeAdjustmentBefore != nil else { return hubSize = value }
        draggedHubSize = value
        menuSizeDrags.send(configuration(menuSize: menuSize, hubSize: value))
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
            if !MenuAppearanceConfiguration.isSameMenuSize(menuSize, dragged) { menuSize = dragged }
            menuSizeDrags.send(configuration)
        }
        if let dragged = draggedHubSize {
            draggedHubSize = nil
            if hubSize != dragged { hubSize = dragged }
            menuSizeDrags.send(configuration)
        }
        menuSizeAdjustmentBefore = nil
        appendHistory(before: before, after: configuration)
    }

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

    private func commit(_ value: Any, forKey key: String) {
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

    private func apply(_ appearance: MenuAppearanceConfiguration) {
        suppressNotifications = true
        applyingHistory = true
        theme = appearance.theme
        menuSize = appearance.menuSize
        hubSize = appearance.hubSize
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
