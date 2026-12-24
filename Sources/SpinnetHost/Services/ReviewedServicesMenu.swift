import AppKit
import SpinnetCore

/// The Status Item's Homebrew Services: one row for each service, with Start
/// or Stop in it, and no third level. A Host-generated section, not
/// Plugin-supplied menu content or a resident helper.
final class ReviewedServicesMenuController: NSObject {
    private var model: ReviewedServicesSurface?
    private var owner: PluginID?
    private let menu = HostRowMenu()
    private var item: NSMenuItem?
    /// The titles beside the row, which its trailing text lines up with.
    private var siblings: [String] = []
    /// The icon that names the Plugin the services come from.
    var icon: (PluginID) -> MenuItemIcon? = { _ in nil }
    private var isOpen = false
    private var generation = UUID()
    private var observers: [NSObjectProtocol] = []
    private var sessionActive = true
    private var displaysAwake = true

    override init() {
        super.init()
        menu.onOpen = { [weak self] in self?.opened() }
        menu.onClose = { [weak self] in self?.hide() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                if note.name == NSWorkspace.sessionDidBecomeActiveNotification { self.sessionActive = true }
                if note.name == NSWorkspace.sessionDidResignActiveNotification { self.sessionActive = false }
                if note.name == NSWorkspace.screensDidSleepNotification { self.displaysAwake = false }
                if note.name == NSWorkspace.screensDidWakeNotification { self.displaysAwake = true }
                self.model?.setVisible(self.isOpen && self.sessionActive && self.displaysAwake)
            })
        }
    }
    func show(_ model: ReviewedServicesSurface, owner: PluginID) {
        self.model?.close(); generation = UUID()
        self.model = model; self.owner = owner
        model.onChange = { [weak self] in self?.update() }
        update()
        model.setVisible(isOpen && sessionActive && displaysAwake)
    }
    func invalidate(_ owner: PluginID) {
        guard self.owner == owner else { return }
        close()
    }
    func close() {
        model?.close(); model = nil; self.owner = nil; generation = UUID(); update()
    }
    func append(to parent: NSMenu, siblings: [String]) {
        guard model != nil else { return }
        // Transfer the submenu without changing its delegate or its controls.
        menu.supermenu?.items.first(where: { $0.submenu === menu })?.submenu = nil
        let item = NSMenuItem(title: localized("Homebrew Services"), action: nil, keyEquivalent: "")
        item.showIcon(owner.flatMap(icon)?.menuImage(side: NSMenuItem.iconSide, appearance: NSApp.effectiveAppearance))
        self.item = item
        self.siblings = siblings
        updateItem()
        parent.addItem(item); parent.addItem(.separator())
    }
    /// The Status Item menu opened. A row that says there are no services
    /// cannot be opened to read them again, so it reads now.
    func parentOpened() {
        guard let model, model.hasNoServices else { return }
        isOpen = true; model.setVisible(sessionActive && displaysAwake)
    }
    private func opened() {
        isOpen = true; model?.setVisible(sessionActive && displaysAwake); update()
    }
    private func updateItem() {
        guard let item, let model else { return }
        let isEmpty = model.hasNoServices
        item.isEnabled = !isEmpty
        if isEmpty {
            item.submenu = nil
            item.setTrailing(localized("None"), of: localized("Homebrew Services"), besides: siblings)
        } else if item.submenu !== menu {
            item.attributedTitle = nil
            item.title = localized("Homebrew Services")
            item.setAccessibilityLabel(item.title)
            item.submenu = menu
        }
    }
    func hide() {
        isOpen = false
        let token = generation
        // AppKit delivers a selected item's action after menuDidClose. Allow
        // that one synchronous selection to enter Host Confirmation first.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isOpen, self.generation == token else { return }
            self.model?.setVisible(false)
        }
    }
    private func update() {
        updateItem()
        menu.removeAllItems()
        guard let model else { return }
        guard !model.rows.isEmpty else {
            let row = NSMenuItem(title: model.localizedProblem ?? model.localizedPlaceholder, action: nil, keyEquivalent: "")
            row.isEnabled = false; menu.addItem(row)
            return
        }
        let icon = owner.flatMap(self.icon)
        for service in model.rows {
            let operation: ReviewedServicesSurface.Operation = service.isLoaded ? .stop : .start
            let title = operation == .start ? localized("Start") : localized("Stop")
            let choice: (() -> Void)? = service.userOwned && model.canChoose(operation, name: service.name)
                ? { [weak self, generation] in self?.choose(operation, name: service.name, generation: generation) } : nil
            var content = HostMenuRow.Content(icon: icon, title: service.name, news: service.localizedStatus,
                                              dot: service.statusColor, opensOnClick: false)
            if !service.userOwned {
                content.trailing = .lock
            } else if let choice {
                content.trailing = .button(title: title, label: localized("\(title) \(service.name)"), action: choice)
            }
            menu.addRow(content, perform: choice)
        }
    }
    private func choose(_ operation: ReviewedServicesSurface.Operation, name: String, generation: UUID) {
        guard generation == self.generation, let model else { return }
        do { try model.choose(operation, name: name) }
        catch { NSSound.beep() }
    }
    deinit { model?.close(); observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) } }
}

extension ReviewedServicesSurface.Row {
    var statusColor: NSColor {
        switch status {
        case _ where !userOwned: return HostStyle.Chrome.tertiary
        case "started", "scheduled": return HostStyle.Status.done // Not localized: Homebrew's status
        case "error": return HostStyle.Status.failed // Not localized: Homebrew's status
        default: return HostStyle.Chrome.tertiary
        }
    }
}
