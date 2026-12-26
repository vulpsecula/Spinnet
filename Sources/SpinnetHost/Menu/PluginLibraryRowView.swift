import AppKit
import SpinnetCore

/// A Plugin card in the Library (DESIGN.md, Plugin card): 192 × 96 on the
/// group-card fill, 12 in. The Plugin Icon at 28 with its state, or its
/// Update or Allow button, at the right; the name in 13 semibold; then the Slot locator,
/// where the Plugin sits, and its version. The ⋯ button shows on hover and
/// opens the card's menu; the card rings in the accent while it is open. A
/// double-click opens the Plugin's details.
final class PluginLibraryRowView: LibraryRowCardView, NSDraggingSource, NSGestureRecognizerDelegate, NSViewToolTipOwner, NSMenuDelegate {
    let preset: MenuItemPreset
    private let onFill: () -> Void
    private let onDetails: (() -> Void)?
    /// Nil when the Plugin has nothing to set.
    private let onSettings: (() -> Void)?
    /// Nil where the card only places its Plugin.
    private let onRemove: (() -> Void)?
    private let updates: PluginUpdatesModel?
    private var canFillSelectedSlot: Bool
    private var helpTargets: [NSView] = []
    private weak var trailingHelpTarget: NSView?
    private var helpWarning: String?
    private let icon: MenuItemIconImageView
    private weak var dragGhost: MenuDragGhost?
    private let canDrag: Bool
    private let unavailableOpacity: CGFloat
    private let detail: HostLabel
    private let versionLabel: HostLabel
    private let availableVersion: String?
    private let installedVersion: String
    private let sourceHelp: String
    private var detailToolTip: NSView.ToolTipTag?
    private var detailToolTipArea: NSRect?
    private let body: PluginCardBody
    private let more: PluginLibraryMoreButton
    var presentContextMenu: (NSMenu, NSPoint, NSView) -> Void = { menu, anchor, view in
        menu.popUp(positioning: nil, at: anchor, in: view)
    }

    /// `place` names where the Plugin sits ("Slot 1", "Not on the Menu");
    /// `slots` are its 1-based Slot numbers among `slotCount`.
    init(preset: MenuItemPreset, version: String, place: String, slots: [Int] = [], slotCount: Int = 8,
         source: String, updates: PluginUpdatesModel?,
         help: String, canFillSelectedSlot: Bool, draggable: Bool = true, onFill: @escaping () -> Void,
         onAllow: @escaping () -> Void = {}, onDetails: (() -> Void)? = nil, onSettings: (() -> Void)? = nil,
         onRemove: (() -> Void)?) {
        self.preset = preset
        installedVersion = version
        self.updates = updates
        self.canFillSelectedSlot = canFillSelectedSlot
        canDrag = preset.isAvailable && draggable
        self.onFill = onFill
        self.onDetails = onDetails
        self.onSettings = onSettings
        self.onRemove = onRemove
        let awaitsAgreement = preset.unavailableReason == .capabilityDenied
        unavailableOpacity = preset.isAvailable || awaitsAgreement ? 1 : 0.45
        let icon = MenuItemIconImageView(icon: MenuItemIcon(preset: preset), side: HostStyle.Settings.Control.sm, symbolPointSize: 17, tint: .controlAccentColor)
        self.icon = icon
        let status = updates?.status(for: preset.pluginID)
        let warning = (status == .failed || status == .refused) ? updates?.message(for: preset.pluginID) : nil
        let helpText = preset.localizedUnavailableReason ?? help
        let name = HostLabel(preset.name, style: HostStyle.Settings.Font.bodyStrong)
        name.lineLimit = 1
        versionLabel = HostLabel(version, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        versionLabel.lineLimit = 1
        availableVersion = status == .available ? updates?.availableVersion(for: preset.pluginID) : nil
        detail = HostLabel(place, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        detail.lineLimit = 1
        detail.truncationMode = .middle
        sourceHelp = warning ?? "\(place) · \(source)"

        var trailing: NSView?
        if status == .available, let updates {
            trailing = Self.updateButton(preset, updates: updates)
        } else if status == .checking {
            let height = HostStyle.Settings.Control.sm
            trailing = PluginLibraryFixedFrame(PluginLibraryProgressIndicator(), width: height, height: height)
        } else if warning != nil {
            trailing = SettingsStatusPill(text: localized("Update failed"), tone: .failed)
        } else if awaitsAgreement {
            trailing = Self.allowButton(preset, action: onAllow)
        } else if !preset.isAvailable {
            trailing = SettingsStatusPill(text: localized("Unavailable"), tone: .neutral)
        } else if preset.needsPluginSettings || (preset.readiness != .readyToUse && slots.isEmpty) {
            // A Preset on the Menu was set up as it was placed; what is left
            // to do there is only the Plugin's own settings.
            trailing = SettingsStatusPill(text: localized("Needs setup"), tone: .attention)
        }
        helpWarning = warning
        more = PluginLibraryMoreButton(icon: .ellipsis, label: localized("More Actions for \(preset.name)"),
                                       size: HostStyle.Settings.Control.sm, tracksHover: false)
        let well = PluginCardIconWell(icon)
        body = PluginCardBody(icon: well, trailing: trailing, more: more, name: name,
                              locator: PluginSlotLocatorView(slotCount: slotCount, litSlots: slots),
                              place: detail, version: versionLabel)
        super.init(content: PluginLibraryLine([body], spacing: 0, flexible: 0), label: preset.localizedAccessibilityLabel)
        more.actionHandler = { [weak self] in self?.showMenu() }
        alphaValue = unavailableOpacity
        helpTargets = [name, versionLabel, detail, more]
        trailingHelpTarget = trailing
        applyHelp(helpText)
        setAccessibilityHelp(nil)
        updateAccessibilityActions()
        if onDetails != nil {
            let click = NSClickGestureRecognizer(target: self, action: #selector(openDetails))
            click.numberOfClicksRequired = 2
            click.delegate = self
            addGestureRecognizer(click)
        }
        if canDrag {
            let pan = NSPanGestureRecognizer(target: self, action: #selector(trackDrag(_:)))
            pan.delegate = self
            addGestureRecognizer(pan)
        }
        updateVersionLabel()
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hostEnvironmentDidChange() {
        icon.symbolPointSize = 17 * hostEnvironment.textScale
        updateVersionLabel()
        needsLayout = true
    }

    private func updateVersionLabel() {
        guard let availableVersion else { return }
        let text = NSMutableAttributedString(string: installedVersion + " → ")
        text.append(NSAttributedString(string: availableVersion, attributes: [
            .foregroundColor: NSColor.controlAccentColor,
            .font: HostStyle.Settings.Font.bodySmStrong.nsFont(scale: hostEnvironment.textScale)
        ]))
        versionLabel.attributedText = text
    }

    override func placeContent() {
        super.placeContent()
        content.layoutSubtreeIfNeeded()
        guard detailToolTipArea != detail.bounds else { return }
        detailToolTipArea = detail.bounds
        if let detailToolTip { detail.removeToolTip(detailToolTip) }
        detailToolTip = detail.addToolTip(detail.bounds, owner: self, userData: nil)
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        sourceHelp
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = contextMenu()
        menu.delegate = self
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) { isMenuOpen = true }
    func menuDidClose(_ menu: NSMenu) { isMenuOpen = false }

    override func accessibilityPerformShowMenu() -> Bool {
        showMenu()
        return true
    }

    override func pointerMoved(inside: Bool) {
        super.pointerMoved(inside: inside)
        body.showsMore = inside || isMenuOpen
    }

    /// Rings the card its Plugin was looked for by, long enough to be seen.
    func markForAMoment() {
        isMarked = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.isMarked = false }
    }

    private var isMarked = false { didSet { ringed = isMarked || isMenuOpen } }

    private var isMenuOpen = false {
        didSet {
            ringed = isMarked || isMenuOpen
            body.showsMore = isMenuOpen || isUnderPointer
        }
    }

    /// Opens the card's menu under the ⋯ button.
    func showMenu() {
        isMenuOpen = true
        defer { isMenuOpen = false }
        layoutSubtreeIfNeeded()
        let anchor = more.convert(more.menuAnchorBelow, to: self)
        presentContextMenu(contextMenu(), anchor, self)
    }

    /// The selected Slot changed: its help and Add follow without a new card.
    func update(help: String, canFillSelectedSlot: Bool) {
        if self.canFillSelectedSlot != canFillSelectedSlot {
            self.canFillSelectedSlot = canFillSelectedSlot
            updateAccessibilityActions()
        }
        applyHelp(preset.localizedUnavailableReason ?? help)
    }

    /// The same choices as the card's menu: Add only while the selected Slot
    /// is empty, because placing on a Menu Item replaces it.
    private func updateAccessibilityActions() {
        func action(_ name: String, _ run: (() -> Void)?) -> NSAccessibilityCustomAction? {
            run.map { run in NSAccessibilityCustomAction(name: name) { run(); return true } }
        }
        setAccessibilityCustomActions([
            action(localized("Add \(preset.name) to selected Slot"), canFillSelectedSlot ? onFill : nil),
            action(localized("Plugin Details: \(preset.name)"), onDetails),
            action(localized("Plugin Settings: \(preset.name)"), onSettings),
            action(localized("Remove Plugin: \(preset.name)"), onRemove)
        ].compactMap { $0 })
    }

    private func applyHelp(_ helpText: String) {
        guard toolTip != helpText else { return }
        trailingHelpTarget?.setAccessibilityHelp(helpWarning ?? helpText)
        toolTip = helpText
        for child in helpTargets { child.setAccessibilityHelp(helpText) }
    }

    @objc private func openDetails() { onDetails?() }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in Self.menuItems(preset, updates: updates, onFill: canFillSelectedSlot ? onFill : nil, onDetails: onDetails,
                                   onSettings: onSettings, onRemove: onRemove) { menu.addItem(item) }
        return menu
    }

    /// What an installed Plugin offers, on its card and in its details.
    static func menuItems(_ preset: MenuItemPreset, updates: PluginUpdatesModel?, onFill: (() -> Void)?, onDetails: (() -> Void)?,
                          onSettings: (() -> Void)?, onRemove: (() -> Void)?) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        if let onFill { items.append(HostMenuItem(localized("Add to Selected Slot"), icon: .plus, action: onFill)) }
        if onFill != nil, onDetails != nil || onSettings != nil || onRemove != nil { items.append(.separator()) }
        if let onDetails { items.append(HostMenuItem(localized("Plugin Details"), icon: .info, action: onDetails)) }
        if let onSettings { items.append(HostMenuItem(localized("Plugin Settings"), icon: .settings, action: onSettings)) }
        if let updates, updates.offersUpdates(for: preset.pluginID) {
            items.append(HostMenuItem(localized("Check for Update"), icon: .refreshCw) { updates.checkForUpdate(preset.pluginID) })
        }
        guard let onRemove else { return items }
        return items + [.separator(), HostMenuItem(localized("Remove"), icon: .trash2, action: onRemove)]
    }

    static func updateButton(_ preset: MenuItemPreset, updates: PluginUpdatesModel) -> PluginLibraryButton {
        accentButton(localized("Update"), label: localized("Update \(preset.name) to \(updates.availableVersion(for: preset.pluginID) ?? "")")) {
            updates.update(preset.pluginID)
        }
    }

    /// Lists what the Plugin asks for before it allows it.
    static func allowButton(_ preset: MenuItemPreset, action: @escaping () -> Void) -> PluginLibraryButton {
        accentButton(localized("Allow"), label: localized("Allow \(preset.name)"), action: action)
    }

    private static func accentButton(_ text: String, label: String, action: @escaping () -> Void) -> PluginLibraryButton {
        let title = HostLabel(text, style: HostStyle.Settings.Font.bodyStrong, color: .white)
        let capsule = PluginLibraryCapsule([title], padding: HostStyle.Settings.Space.s3,
                                           height: HostStyle.Settings.Control.sm,
                                           width: max(70, title.intrinsicContentSize.width + 2 * HostStyle.Settings.Space.s3),
                                           cornerRadius: HostStyle.Settings.Radius.sm)
        capsule.fill = { (HostStyle.accentGradient.top, HostStyle.accentGradient.bottom) }
        capsule.border = { .clear }
        return PluginLibraryButton(title: label, content: capsule, action: action)
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        var view = hitTest(superview?.convert(event.locationInWindow, from: nil) ?? .zero)
        while let hit = view, hit !== self {
            if hit is NSButton { return false }
            view = hit.superview
        }
        return !(gestureRecognizer is NSPanGestureRecognizer) || canDrag && dragGhost == nil
    }

    /// Written as the Menu's own type, so no other App takes the card.
    func dragPasteboardWriter() -> NSPasteboardWriting? {
        guard canDrag else { return nil }
        let item = NSPasteboardItem()
        item.setString(preset.id, forType: RadialMenuView.libraryPresetPasteboardType)
        return item
    }

    @objc private func trackDrag(_ recognizer: NSPanGestureRecognizer) {
        guard recognizer.state == .began, let window, let event = window.currentEvent,
              let writer = dragPasteboardWriter() else { return }
        let item = NSDraggingItem(pasteboardWriter: writer)
        let preview = NSImage(size: NSSize(width: 2, height: 2), flipped: false) { rect in
            NSColor.white.withAlphaComponent(0.01).setFill()
            rect.fill()
            return true
        }
        let point = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2), contents: preview)
        beginGhost(in: window, at: NSEvent.mouseLocation)
        beginDraggingSession(with: [item], event: event, source: self).animatesToStartingPositionsOnCancelOrFail = false
    }

    func beginGhost(in window: NSWindow, at point: NSPoint, followsPointer: Bool = true) {
        guard canDrag, dragGhost == nil else { return }
        dragGhost = MenuDragGhost.begin(in: window,
            icon: MenuDragGhost.iconImage(icon.icon, appearance: window.effectiveAppearance),
            title: preset.name, at: point, followsPointer: followsPointer, endsOnRelease: true, onEnd: { [weak self] in
                guard let self else { return }
                dragGhost = nil
                alphaValue = unavailableOpacity
            })
        if dragGhost != nil { alphaValue = HostStyle.Settings.draggedPluginCardOpacity }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if operation.isEmpty { dragGhost?.cancel() }
    }
}
