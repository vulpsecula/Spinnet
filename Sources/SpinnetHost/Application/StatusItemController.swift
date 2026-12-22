import AppKit
import SpinnetWindowing
import Combine
import SpinnetCore

final class StatusItemController: NSObject, NSMenuDelegate {
    private let actionTarget: StatusItemActionTarget
    private let activities: HostActivities?
    /// The owner's Plugin Icon for a Host Activity row (#142).
    var pluginIcon: (PluginID) -> NSImage? = { _ in nil } {
        didSet { taskWindows?.pluginIcon = pluginIcon }
    }
    private let taskWindows: TaskDetailWindows?
    /// A newer Spinnet release is listed first and opens its release page.
    private let releases: SpinnetReleaseChecksModel?
    private var releaseObservation: AnyCancellable?
    private let services = ReviewedServicesMenuController()
    private var observation: UUID?
    private weak var openMenu: NSMenu?
    private var cancelTick: (() -> Void)?
    private let scheduleTick: (@escaping () -> Void) -> (() -> Void)

    /// Created once at install and then only shown or hidden, so it keeps the
    /// place the user Command-dragged it to.
    private(set) var statusItem: NSStatusItem?
    /// The saved Show Status Item preference. While it is off the Status Item
    /// still shows while any Host Activity is retained, so its controls stay
    /// reachable.
    private var showsStatusItem = true

    init(openSettings: @escaping () -> Void, quit: @escaping () -> Void, activities: HostActivities? = nil,
         releases: SpinnetReleaseChecksModel? = nil,
         scheduleTick: @escaping (@escaping () -> Void) -> (() -> Void) = HostActivityListModel.schedule) {
        self.scheduleTick = scheduleTick
        self.activities = activities
        self.releases = releases
        let taskWindows = activities.map { TaskDetailWindows(activities: $0) }
        self.taskWindows = taskWindows
        actionTarget = StatusItemActionTarget(openSettings: openSettings, quit: quit,
                                              stop: { activities?.stop($0) },
                                              openTask: { taskWindows?.show($0) },
                                              clearEndedTasks: { activities?.clearEndedTasks() },
                                              openRelease: { releases?.openAvailableRelease() })
        super.init()
        releaseObservation = releases?.$status.dropFirst().removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if let menu = self.openMenu { self.replaceItems(in: menu) } else { self.statusItem?.menu = self.makeMenu() }
            }
        }
        observation = activities?.observeChanges { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                if let menu = self.openMenu { self.replaceItems(in: menu); self.reconcileTick() }
                else { self.statusItem?.menu = self.makeMenu() }
                self.reconcileVisibility()
            }
        }
    }

    deinit { cancelTick?(); if let observation { activities?.removeChangeObserver(observation) } }

    func install() {
        guard statusItem == nil else { return }
        let statusItem = HostScreenPresence.makeStatusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "Spinnet Status Item" // Not localized: the saved position's name
        statusItem.button?.image = Self.makeStatusItemImage()
        statusItem.button?.setAccessibilityLabel(localized("Spinnet Status Item"))
        statusItem.button?.setAccessibilityHelp(localized("Open Settings, stop ongoing activities, or Quit Spinnet."))
        statusItem.button?.toolTip = localized("Spinnet Status Item")
        statusItem.menu = makeMenu()
        self.statusItem = statusItem
        reconcileVisibility()
    }

    private static func makeStatusItemImage() -> NSImage? {
        SpinnetMark.templateImage(side: 18)
            ?? NSImage(systemSymbolName: "circle.hexagongrid.fill", accessibilityDescription: "Spinnet")
    }

    func setShowsStatusItem(_ shows: Bool) {
        showsStatusItem = shows
        reconcileVisibility()
    }

    /// Shows or hides the Status Item. An open menu is never pulled away;
    /// the Status Item hides once the menu closes.
    private func reconcileVisibility() {
        guard let statusItem else { return }
        let shown = showsStatusItem || !(activities?.list() ?? []).isEmpty
        if shown { statusItem.isVisible = true }
        else if openMenu == nil { statusItem.isVisible = false }
    }

    func showServices(_ model: ReviewedServicesSurface, owner: PluginID) {
        services.show(model, owner: owner)
        if let menu = openMenu { replaceItems(in: menu) }
        else { statusItem?.menu = makeMenu() }
    }
    func invalidateServices(_ owner: PluginID) {
        services.invalidate(owner)
        if let menu = openMenu { replaceItems(in: menu) }
        else { statusItem?.menu = makeMenu() }
    }
    func closeServices() {
        services.close()
        if let menu = openMenu { replaceItems(in: menu) }
        else { statusItem?.menu = makeMenu() }
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu(title: localized("Spinnet Status Item"))
        menu.autoenablesItems = false
        menu.delegate = self
        menu.setAccessibilityLabel(localized("Spinnet Status Item Menu"))

        if let release = releases?.availableRelease {
            let releaseItem = NSMenuItem(title: localized("Spinnet \(release.version) Is Available"),
                                         action: #selector(StatusItemActionTarget.openRelease(_:)), keyEquivalent: "")
            releaseItem.image = PhosphorIcon.arrowCircleUp.image(size: 17, color: HostStyle.accent)
            releaseItem.attributedTitle = NSAttributedString(string: releaseItem.title, attributes: [
                .font: HostStyle.Settings.Font.bodyStrong.nsFont(scale: 1), .foregroundColor: HostStyle.accent
            ])
            releaseItem.target = actionTarget
            releaseItem.setAccessibilityHelp(localized("Open the release page on GitHub. Nothing is downloaded."))
            menu.addItem(releaseItem)
            menu.addItem(.separator())
        }

        let settingsItem = NSMenuItem(
            title: localized("Settings…"),
            action: #selector(StatusItemActionTarget.openSettings(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = actionTarget
        settingsItem.setAccessibilityLabel(localized("Settings"))
        settingsItem.setAccessibilityHelp(localized("Open Spinnet Settings."))
        menu.addItem(settingsItem)
        menu.addItem(.separator())

        let listedActivities = activities?.list() ?? []
        if !listedActivities.isEmpty {
            if #available(macOS 14.0, *) {
                menu.addItem(.sectionHeader(title: localized("Host Activity")))
            } else {
                let header = NSMenuItem(title: localized("Host Activity"), action: nil, keyEquivalent: "")
                header.isEnabled = false
                menu.addItem(header)
            }
        }
        for activity in listedActivities {
            let isTask = activity.kind == "task"
            let item = NSMenuItem(title: activity.activityRowTitle,
                action: isTask ? #selector(StatusItemActionTarget.openTask(_:))
                    : activity.canStop ? #selector(StatusItemActionTarget.stop(_:)) : nil, keyEquivalent: "")
            item.target = actionTarget
            item.representedObject = activity.id
            item.identifier = NSUserInterfaceItemIdentifier("activity-status:" + activity.id)
            item.isEnabled = isTask || activity.canStop
            if isTask { item.setAccessibilityLabel(localized("Open Task details for \(activity.localizedName)")) }
            let open: (() -> Void)? = isTask ? { [weak menu, weak taskWindows] in
                menu?.cancelTracking()
                taskWindows?.show(activity.id)
            } : nil
            item.view = HostActivityMenuRow(activity: activity, pluginIcon: pluginIcon(activity.owner), open: open) {
                [weak menu, weak activities] in
                menu?.cancelTracking()
                activities?.stop(activity.id)
            }
            menu.addItem(item)
        }
        if listedActivities.contains(where: \.taskIsEnded) {
            let clear = NSMenuItem(title: localized("Clear Ended Tasks"), action: #selector(StatusItemActionTarget.clearEndedTasks(_:)), keyEquivalent: "")
            clear.target = actionTarget
            clear.setAccessibilityHelp(localized("Clear all ended Tasks."))
            menu.addItem(clear)
        }
        if !listedActivities.isEmpty { menu.addItem(.separator()) }

        services.append(to: menu)
        let quitItem = NSMenuItem(
            title: localized("Quit Spinnet"),
            action: #selector(StatusItemActionTarget.quit(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = actionTarget
        quitItem.setAccessibilityLabel(localized("Quit Spinnet"))
        quitItem.setAccessibilityHelp(localized("Quit the Spinnet Host."))
        menu.addItem(quitItem)
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        openMenu = menu
        replaceItems(in: menu)
        reconcileTick()
    }

    func menuDidClose(_ menu: NSMenu) {
        services.hide()
        openMenu = nil
        cancelTick?(); cancelTick = nil
        reconcileVisibility()
    }

    private func replaceItems(in menu: NSMenu) {
        let current = makeMenu()
        menu.removeAllItems()
        for item in current.items { current.removeItem(item); menu.addItem(item) }
    }

    private func reconcileTick() {
        guard openMenu != nil, activities?.list().contains(where: { $0.remainingSeconds != nil || $0.taskStartedAt != nil }) == true else {
            cancelTick?(); cancelTick = nil; return
        }
        if cancelTick == nil { cancelTick = scheduleTick { [weak self] in self?.refreshCountdowns() } }
    }

    private func refreshCountdowns() {
        guard let menu = openMenu else { return }
        let statuses = Dictionary(uniqueKeysWithValues: (activities?.list() ?? []).map { ("activity-status:" + $0.id, $0) })
        // Update titles in place: a second tick must not replace the menu
        // or disturb the user pointing at its Stop control.
        for item in menu.items {
            if let id = item.identifier?.rawValue, let activity = statuses[id] {
                (item.view as? HostActivityMenuRow)?.updateStatus(activity)
            }
        }
        reconcileTick()
    }

}

private final class StatusItemActionTarget: NSObject {
    private let openSettingsAction: () -> Void
    private let quitAction: () -> Void
    private let stopAction: (String) -> Void
    private let openTaskAction: (String) -> Void
    private let clearEndedTasksAction: () -> Void
    private let openReleaseAction: () -> Void

    init(openSettings: @escaping () -> Void, quit: @escaping () -> Void, stop: @escaping (String) -> Void,
         openTask: @escaping (String) -> Void, clearEndedTasks: @escaping () -> Void,
         openRelease: @escaping () -> Void) {
        openSettingsAction = openSettings
        quitAction = quit
        stopAction = stop
        openTaskAction = openTask
        clearEndedTasksAction = clearEndedTasks
        openReleaseAction = openRelease
    }

    @objc func openRelease(_ sender: Any?) {
        openReleaseAction()
    }

    @objc func openSettings(_ sender: Any?) {
        openSettingsAction()
    }

    @objc func quit(_ sender: Any?) {
        quitAction()
    }

    @objc func stop(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        stopAction(id)
    }
    @objc func openTask(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        openTaskAction(id)
    }
    @objc func clearEndedTasks(_ sender: Any?) { clearEndedTasksAction() }
}
