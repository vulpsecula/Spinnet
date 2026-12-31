import AppKit
import SpinnetWindowing
import Carbon
import SpinnetCore

struct MenuHubSnapshot: Equatable {
    let appName: String?
    let showsIcon: Bool
    let showsSpinnet: Bool
}

struct MenuPresentationGeometrySnapshot: Equatable {
    let layout: RadialMenuLayout
    let overlayFrame: CGRect
    let contentSize: CGSize
}

private final class MenuBackdropView: NSView {
    let menuView: RadialMenuView
    private let glass = NSVisualEffectView()
    private var liquid: NSView?

    init(menuView: RadialMenuView) {
        self.menuView = menuView
        super.init(frame: menuView.frame)
        if #available(macOS 26.0, *) {
            let pane = MenuLiquidGlassView(frame: bounds, cut: menuView.glassCut)
            liquid = pane
            addSubview(pane)
        } else {
            glass.material = .popover
            glass.blendingMode = .behindWindow
            glass.state = .active
            addSubview(glass)
        }
        addSubview(menuView)
        menuView.usesLiquidGlass = liquid != nil
        menuView.drawsOverGlass = true
        menuView.onGlassShapeChange = { [weak self] in self?.updateMask() }
        fitToMenu()
    }

    required init?(coder: NSCoder) {
        fatalError("MenuBackdropView is not decoded from a nib")
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitToMenu()
    }

    private func fitToMenu() {
        menuView.frame = bounds
        glass.frame = bounds
        liquid?.frame = bounds
        updateMask()
    }

    func updateMask() {
        if #available(macOS 26.0, *), let pane = liquid as? MenuLiquidGlassView {
            pane.isHidden = HostStyle.reduceTransparency
            pane.show(appearance: menuView.appearance)
            return
        }
        glass.isHidden = HostStyle.reduceTransparency
        // This blur takes a picture for a mask, which cannot be animated: it
        // is cut to the shape the keys are rising to.
        let shape = menuView.at(.infinity) { menuView.glassShape }
        glass.maskImage = NSImage(size: bounds.size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(shape)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            return true
        }
    }
}

final class MenuPresentationController {
    private var layout: RadialMenuLayout
    private let panel: NSPanel
    private var menuView: RadialMenuView
    private var slots: [MenuSlotPresentation]
    private var appearanceConfiguration: MenuAppearanceConfiguration
    private var alternateActionMode: AlternateActionMode
    private var menuViewAppearanceNeedsSync = false
    private var outsideClickMonitor: Any?
    private var localMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?
    private var spaceChangeObserver: NSObjectProtocol?
    private var actionMenu: NSMenu?
    private let icons: CurrentAppIcons
    private(set) var currentApp: CurrentApp?
    private var currentAppIcon: NSImage?

    private(set) var isOpen = false
    /// A registered Carbon hot key owns Escape; monitors are its fallback.
    var escapeHotkeyRegistered = false
    var onPrimaryAction: ((ActionID) -> Void)?
    var onActionMenuSelection: ((ActionID) -> Void)?
    var onEmptySlotActivated: ((Int) -> Void)?
    var onDismiss: (() -> Void)?
    var presentActionMenu: (NSMenu, NSPoint, NSView) -> Void = { menu, point, view in
        menu.popUp(positioning: nil, at: point, in: view)
    }
    /// Rebuilt right before every Menu interaction: Actions that rely on a
    /// resource can become unavailable while the Menu is open.
    var onRefresh: ((CurrentApp?) -> [MenuSlotPresentation])?

    init(
        items: [MenuSlotPresentation],
        appearance: MenuAppearanceConfiguration = MenuAppearanceConfiguration(),
        alternateActionMode: AlternateActionMode = .rightClick,
        icons: CurrentAppIcons = CurrentAppIcons()
    ) {
        self.icons = icons
        self.slots = items
        self.appearanceConfiguration = appearance
        self.alternateActionMode = alternateActionMode
        self.layout = appearance.layout(slotCount: items.count)
        self.menuView = RadialMenuView(slots: items)
        menuView.applyAppearance(appearance)
        menuView.alternateActionMode = alternateActionMode
        self.panel = HostPanel(
            contentRect: menuView.bounds,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = MenuBackdropView(menuView: menuView)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior.insert(.stationary)
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.appearance = appearance.appearance

        configureMenuView()
    }

    private func reload(items: [MenuSlotPresentation]) {
        if isOpen { dismiss() }
        self.slots = items
        self.layout = appearanceConfiguration.layout(slotCount: items.count)
        self.menuView = RadialMenuView(slots: items)
        menuView.applyAppearance(appearanceConfiguration)
        menuView.alternateActionMode = alternateActionMode
        menuViewAppearanceNeedsSync = false
        panel.appearance = appearanceConfiguration.appearance
        panel.contentView = MenuBackdropView(menuView: menuView)
        configureMenuView()
        menuView.showCurrentApp(currentApp, icon: currentAppIcon)
    }

    /// Call after anything the Menu shows may have changed. An open Menu
    /// that still holds the same Menu Items is redrawn in place, with its
    /// selection; only a changed composition closes it.
    @discardableResult
    func refresh() -> [MenuSlotPresentation] {
        guard let onRefresh else { return slots }
        let refreshedSlots = onRefresh(currentApp)
        guard slots.map({ $0.item?.configuration }) == refreshedSlots.map({ $0.item?.configuration }) else {
            // A changed composition must not retarget a gesture already in progress.
            reload(items: refreshedSlots)
            return refreshedSlots
        }
        slots = refreshedSlots
        menuView.redraw(slots: refreshedSlots)
        return refreshedSlots
    }

    func applyAppearance(_ appearance: MenuAppearanceConfiguration) {
        guard appearanceConfiguration != appearance else { return }
        if isOpen { dismiss() }
        appearanceConfiguration = appearance
        layout = appearance.layout(slotCount: slots.count)
        // Settings can produce many Appearance samples while the Runtime Mode
        // panel is hidden. Defer AppKit layout and drawing until the next open.
        menuViewAppearanceNeedsSync = true
    }

    func applyAlternateActionMode(_ mode: AlternateActionMode) {
        guard mode != alternateActionMode else { return }
        if isOpen { dismiss() }
        alternateActionMode = mode
        menuView.alternateActionMode = mode
    }

    var presentationSnapshot: (
        theme: String,
        menuSize: String,
        font: String,
        fontWeight: String,
        outerRadius: CGFloat
    ) {
        (
            appearanceConfiguration.theme,
            appearanceConfiguration.menuSize,
            appearanceConfiguration.font,
            appearanceConfiguration.fontWeight,
            layout.outerRadius
        )
    }

    var geometrySnapshot: MenuPresentationGeometrySnapshot {
        MenuPresentationGeometrySnapshot(
            layout: layout,
            overlayFrame: panel.frame,
            contentSize: menuViewAppearanceNeedsSync
                ? CGSize(width: layout.contentDiameter, height: layout.contentDiameter)
                : menuView.bounds.size
        )
    }

    private func configureMenuView() {
        menuView.onPrimarySelection = { [weak self] index in self?.activateSlot(at: index) }
        menuView.onAlternateSelection = { [weak self] index, point in self?.showActions(for: index, at: point) }
        menuView.onAlternateActionSelection = { [weak self] index, action in self?.activateAlternate(action, in: index) }
        menuView.onPrepareAlternateRing = { [weak self] in
            guard let self else { return false }
            self.refresh()
            return self.isOpen
        }
        menuView.onCancel = { [weak self] in self?.dismiss() }
    }

    var hubSnapshot: MenuHubSnapshot {
        MenuHubSnapshot(appName: currentApp?.name, showsIcon: menuView.hubIconRect != nil,
                        showsSpinnet: menuView.hubShowsSpinnet)
    }

    func open(at pointer: CGPoint, currentApp: CurrentApp? = nil) {
        syncMenuViewAppearanceIfNeeded()
        self.currentApp = currentApp
        refreshItemsIfNeeded()
        let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main
        showCurrentApp(currentApp, backingScale: screen?.backingScaleFactor ?? 2)
        guard let screen else { return }
        let usable = screen.usableFrame
        layout = appearanceConfiguration.layout(slotCount: slots.count)
        if alternateActionMode == .alternateRing {
            layout = layout.fittingAlternateRing(in: usable)
        }
        menuView.setRuntimeLayout(layout)
        let padding = alternateActionMode == .alternateRing ? layout.alternateRingPadding : RadialMenuLayout.defaultOverlayPadding
        let center = layout.constrainedCenter(for: pointer, in: usable, padding: padding)
        let radius = layout.outerRadius + layout.alternateRingPadding
        let frame = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        menuView.clearSelection()
        panel.setFrame(frame, display: false)
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        materialise()
        panel.makeKey()
        panel.makeFirstResponder(menuView)
        isOpen = true
        installDismissalMonitors()
    }

    private func materialise() {
        guard let content = panel.contentView else { return }
        content.wantsLayer = true
        guard let layer = content.layer else { return }
        layer.removeAllAnimations()
        // The first frame can be drawn for a time before the animations begin.
        // Unless they fill backwards, it shows the finished Menu: a flash.
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = HostStyle.reduceMotion ? 0.12 : 0.2
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.fillMode = .backwards
        layer.add(fade, forKey: "materialise.opacity")
        guard !HostStyle.reduceMotion else { return }
        let centre = CGPoint(x: content.bounds.midX, y: content.bounds.midY)
        func scaled(_ factor: CGFloat) -> CATransform3D {
            var transform = CATransform3DMakeTranslation(centre.x, centre.y, 0)
            transform = CATransform3DScale(transform, factor, factor, 1)
            return CATransform3DTranslate(transform, -centre.x, -centre.y, 0)
        }
        let spring = CASpringAnimation(keyPath: "sublayerTransform")
        let parameters = HostMotion.openClose.caSpring
        spring.mass = 1
        spring.stiffness = parameters.stiffness
        spring.damping = parameters.damping
        spring.fromValue = NSValue(caTransform3D: scaled(0.94))
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.duration = spring.settlingDuration
        spring.fillMode = .backwards
        layer.sublayerTransform = CATransform3DIdentity
        layer.add(spring, forKey: "materialise.scale")
    }

    private func showCurrentApp(_ app: CurrentApp?, backingScale: CGFloat) {
        currentApp = app
        currentAppIcon = nil
        menuView.showCurrentApp(app, icon: nil)
        guard let app, let side = menuView.hubIconSide else { return }
        let pixelSide = Int((side * backingScale).rounded(.up))
        let show: (NSImage) -> Void = { [weak self] icon in
            guard let self, self.currentApp == app else { return }
            self.currentAppIcon = icon
            self.menuView.showCurrentApp(app, icon: icon)
        }
        if let cached = icons.icon(for: app, pixelSide: pixelSide, loaded: show) { show(cached) }
    }

    private func syncMenuViewAppearanceIfNeeded() {
        guard menuViewAppearanceNeedsSync else { return }
        panel.appearance = appearanceConfiguration.appearance
        menuView.applyAppearance(appearanceConfiguration)
        panel.setContentSize(menuView.bounds.size)
        menuViewAppearanceNeedsSync = false
    }

    func dismiss() {
        guard isOpen else { return }
        removeDismissalMonitors()
        // Ordered out while it handles a press on itself, as when a click
        // in the center closes it, the panel stays on screen as far as the
        // window server is concerned, open to the eye but with no monitors
        // left to close it. Invisible and click-through, it is gone to the
        // user until it opens again.
        // Closing is immediate, not the opening path backwards: a press or a
        // desktop switch must leave nothing to see or click at once.
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.orderOut(nil)
        isOpen = false
        onDismiss?()
    }

    func cancel() {
        guard isOpen else { return }
        if !menuView.cancelAlternateRing() { dismiss() }
    }

    func updateGesture(at screenPoint: CGPoint) {
        guard isOpen else { return }
        let windowPoint = panel.convertPoint(fromScreen: screenPoint)
        menuView.updateRuntimeSelection(at: menuView.convert(windowPoint, from: nil))
    }

    func finishGesture(at screenPoint: CGPoint) {
        guard isOpen else { return }
        updateGesture(at: screenPoint)
        if menuView.alternateRingItemIndex != nil {
            menuView.commitRuntimeSelection()
            if isOpen { dismiss() }
            return
        }
        guard let index = menuView.selectedIndex else {
            dismiss()
            return
        }
        activateSlot(at: index)
    }

    private func activateAlternate(_ actionID: ActionID, in index: Int) {
        let originalConfiguration = slots.indices.contains(index) ? slots[index].item?.configuration : nil
        if let onRefresh { slots = onRefresh(currentApp) }
        guard slots.indices.contains(index), let item = slots[index].item,
              item.configuration == originalConfiguration,
              item.alternateActions.contains(where: { $0.actionID == actionID && $0.isAvailable }) else { return }
        dismiss()
        onActionMenuSelection?(actionID)
    }

    func activateSlot(at index: Int) {
        refreshItemsIfNeeded()
        guard slots.indices.contains(index) else { return }
        dismiss()
        guard let item = slots[index].item else {
            onEmptySlotActivated?(index)
            return
        }
        onPrimaryAction?(item.configuration.primaryActionID)
    }

    private func showActions(for index: Int, at point: CGPoint) {
        guard slots.indices.contains(index) else { return }
        guard slots[index].item != nil else {
            activateSlot(at: index)
            return
        }

        guard let menu = makeActionMenu(for: index) else { return }
        actionMenu = menu
        presentActionMenu(menu, point, menuView)
        actionMenu = nil
    }

    func makeActionMenu(for index: Int) -> NSMenu? {
        refreshItemsIfNeeded()
        guard slots.indices.contains(index), let item = slots[index].item else {
            return nil
        }

        let menu = NSMenu(title: localized("Actions"))
        menu.autoenablesItems = false
        let actions = [item.primaryAction] + item.alternateActions
        for (index, action) in actions.enumerated() {
            let menuItem = NSMenuItem(
                title: action.displayTitle,
                action: #selector(selectActionFromMenu(_:)),
                keyEquivalent: ""
            )
            menuItem.target = self
            menuItem.representedObject = action.actionID.rawValue
            menuItem.isEnabled = action.isAvailable
            menuItem.toolTip = action.toolTip
            menuItem.showIcon(action.icon.menuImage(side: NSMenuItem.iconSide, appearance: menu.appearance ?? NSApp.effectiveAppearance))
            menu.addItem(menuItem)
            if index == 0, !item.alternateActions.isEmpty {
                menu.addItem(.separator())
            }
        }
        return menu
    }

    private func refreshItemsIfNeeded() {
        guard let onRefresh else { return }
        let refreshedSlots = onRefresh(currentApp)
        slots = refreshedSlots
        layout = appearanceConfiguration.layout(slotCount: refreshedSlots.count)
        menuView.reload(slots: refreshedSlots)
        panel.setContentSize(menuView.bounds.size)
    }

    @objc private func selectActionFromMenu(_ sender: NSMenuItem) {
        guard let rawID = sender.representedObject as? String else { return }
        let actionID = ActionID(rawID)
        dismiss()
        // NSMenu sends its item action while the event-tracking run loop is
        // still active. External capture Actions must wait for that mode to
        // finish so the action menu and radial panel leave the screen before
        // the target app freezes its capture frame.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            self?.onActionMenuSelection?(actionID)
        }
    }

    private func installDismissalMonitors() {
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            guard let self, self.isOpen else { return }
            if !self.panel.frame.contains(NSEvent.mouseLocation) {
                self.dismiss()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self, self.isOpen else { return event }
            let point = self.menuView.convert(event.locationInWindow, from: nil)
            guard self.menuView.containsRuntimeAction(at: point) else {
                self.dismiss()
                return nil
            }
            return event
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isOpen else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                if !self.escapeHotkeyRegistered { self.cancel() }
                return nil
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) {
            [weak self] event in
            guard let self, self.isOpen, !self.escapeHotkeyRegistered,
                  event.keyCode == UInt16(kVK_Escape) else { return }
            self.cancel()
        }
        spaceChangeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.dismiss()
        }
    }

    private func removeDismissalMonitors() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        if let spaceChangeObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceChangeObserver) }
        outsideClickMonitor = nil
        localMouseMonitor = nil
        localKeyMonitor = nil
        globalKeyMonitor = nil
        spaceChangeObserver = nil
    }
}
