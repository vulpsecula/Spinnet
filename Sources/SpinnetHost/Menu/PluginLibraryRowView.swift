import AppKit
import SpinnetCore

final class PluginLibraryRowView: LibraryRowCardView, NSDraggingSource, NSGestureRecognizerDelegate, NSViewToolTipOwner {
    let preset: MenuItemPreset
    private let onFill: () -> Void
    private let onSettings: () -> Void
    private let onRemove: () -> Void
    private let updates: PluginUpdatesModel?
    private let canFillSelectedSlot: Bool
    private let icon: MenuItemIconImageView
    private weak var dragGhost: MenuDragGhost?
    private let canDrag: Bool
    private let unavailableOpacity: CGFloat
    private let detail: HostLabel
    private let versionLabel: HostLabel
    private let availableVersion: String?
    private let sourceHelp: String
    private var detailToolTip: NSView.ToolTipTag?

    init(preset: MenuItemPreset, version: String, place: String, source: String, updates: PluginUpdatesModel?,
         help: String, canFillSelectedSlot: Bool, draggable: Bool = true, onFill: @escaping () -> Void,
         onSettings: @escaping () -> Void, onRemove: @escaping () -> Void) {
        self.preset = preset
        self.updates = updates
        self.canFillSelectedSlot = canFillSelectedSlot
        canDrag = preset.isAvailable && draggable
        self.onFill = onFill
        self.onSettings = onSettings
        self.onRemove = onRemove
        unavailableOpacity = preset.isAvailable ? 1 : 0.45
        let icon = MenuItemIconImageView(icon: MenuItemIcon(preset: preset), side: 28, symbolPointSize: 22, tint: .controlAccentColor)
        self.icon = icon
        let status = updates?.status(for: preset.pluginID)
        let warning = (status == .failed || status == .refused) ? updates?.message(for: preset.pluginID) : nil
        let helpText = preset.localizedUnavailableReason ?? help
        let name = HostLabel.library(preset.name, size: 13.5, weight: .semibold, lines: 1)
        versionLabel = HostLabel.library(version, size: 12, weight: .medium, color: HostStyle.Chrome.tertiary, lines: 1)
        var titleParts: [NSView] = [name, versionLabel]
        if preset.isAvailable && preset.readiness != .readyToUse {
            let label = HostLabel.library(localized("Setup"), size: 10.5, weight: .semibold,
                                          color: HostStyle.dynamic(light: 0x9A4A00, dark: 0xFFB45C), lines: 1)
            let setup = PluginLibraryCapsule([label], padding: 6, height: 17)
            setup.fill = { (HostStyle.rgb(0xD96A00).withAlphaComponent(0.13), nil) }
            setup.border = { .clear }
            label.setAccessibilityHelp(helpText)
            titleParts.append(setup)
        }
        availableVersion = status == .available ? updates?.availableVersion(for: preset.pluginID) : nil
        let title = PluginLibraryLine(titleParts, spacing: 6)
        title.centerRounding = .down
        title.compressedChild = 0
        detail = HostLabel.library(warning ?? place, size: 12, color: warning == nil ? HostStyle.Chrome.secondary : .systemOrange, lines: 1)
        detail.truncationMode = .middle
        sourceHelp = warning ?? "\(place) · \(source)"
        let text = PluginLibraryStack()
        text.insets.right = 18
        text.setViews([title, detail], spacing: 1)

        let configureTitle = localized("Configure")
        let configureCapsule = PluginLibraryCapsule([
            PluginLibraryGlyphView(.gearSix, size: 14, color: HostStyle.Chrome.label),
            HostLabel.library(configureTitle, size: 12, weight: .semibold, lines: 1)
        ], padding: 11, height: 28)
        configureCapsule.roundsScaledContentDown = true
        configureCapsule.border = { HostStyle.Chrome.line(0.08) }
        configureCapsule.shadowTint = { HostStyle.faded(HostStyle.Chrome.shadow, 0.08) }
        let settings = PluginLibraryButton(title: localized("Plugin Settings: \(preset.name)"), content: configureCapsule, action: onSettings)
        settings.highlightChanged = { [weak configureCapsule] pressed in
            configureCapsule?.border = { HostStyle.Chrome.line(pressed ? 0.16 : 0.08) }
            configureCapsule?.refreshLayerColors()
        }
        settings.toolTip = localized("Plugin Settings — Grant Access")
        let remove = PluginLibraryToolButton(icon: .trash, label: localized("Remove Plugin: \(preset.name)"), size: 30, action: onRemove)
        remove.toolTip = localized("Remove this Plugin from the Library")

        let iconFrame = PluginLibraryFixedFrame(icon, width: 30, height: 30)
        iconFrame.composesCentering = true
        var children: [NSView] = [iconFrame, text]
        if status == .available, let updates {
            let update = PanelPillButton(title: localized("Update"), prominent: true, height: 28) {
                updates.reviewUpdate(for: preset.pluginID)
            }
            update.setAccessibilityLabel(localized("Update \(preset.name) to \(updates.availableVersion(for: preset.pluginID) ?? "")"))
            children.append(update)
        } else if status == .checking {
            children.append(PluginLibraryFixedFrame(PluginLibraryProgressIndicator(), width: 28, height: 28))
        }
        children.append(contentsOf: [settings, remove])
        let line = PluginLibraryLine(children, spacing: 12, flexible: 1)
        line.insets = NSEdgeInsets(top: 9, left: 12, bottom: 9, right: 10)
        line.minimumHeight = 56
        line.roundsScaledCenterDown = [remove]
        super.init(content: line, label: preset.localizedAccessibilityLabel)
        alphaValue = unavailableOpacity
        toolTip = helpText
        for child in [name, versionLabel, detail, settings, remove] as [NSView] {
            child.setAccessibilityHelp(helpText)
        }
        setAccessibilityHelp(nil)
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name: localized("Add \(preset.name) to selected Slot")) {
            onFill()
            return true
        }])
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
        icon.symbolPointSize = 22 * hostEnvironment.textScale
        updateVersionLabel()
        needsLayout = true
    }

    private func updateVersionLabel() {
        guard let availableVersion else { return }
        let text = NSMutableAttributedString(string: versionLabel.text + " → ")
        text.append(NSAttributedString(string: availableVersion, attributes: [
            .foregroundColor: NSColor.controlAccentColor,
            .font: NSFont.systemFont(ofSize: 12 * hostEnvironment.textScale, weight: .semibold)
        ]))
        versionLabel.attributedText = text
    }

    override func placeContent() {
        super.placeContent()
        content.layoutSubtreeIfNeeded()
        if let detailToolTip { detail.removeToolTip(detailToolTip) }
        detailToolTip = detail.addToolTip(detail.bounds, owner: self, userData: nil)
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        sourceHelp
    }

    override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if canFillSelectedSlot {
            menu.addItem(HostMenuItem(localized("Add to Selected Slot"), action: onFill))
            menu.addItem(.separator())
        }
        menu.addItem(HostMenuItem(localized("Plugin Settings…"), action: onSettings))
        if let updates, updates.offersUpdates(for: preset.pluginID) {
            menu.addItem(HostMenuItem(localized("Check for Update")) { [preset] in updates.checkForUpdate(preset.pluginID) })
        }
        menu.addItem(.separator())
        menu.addItem(HostMenuItem(localized("Remove…"), action: onRemove))
        return menu
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        var view = hitTest(superview?.convert(event.locationInWindow, from: nil) ?? .zero)
        while let hit = view, hit !== self {
            if hit is NSButton { return false }
            view = hit.superview
        }
        return canDrag && dragGhost == nil
    }

    func dragPasteboardWriter() -> NSPasteboardWriting? {
        canDrag ? NSString(string: preset.id) : nil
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

    func beginGhost(in window: NSWindow, at point: NSPoint) {
        guard canDrag, dragGhost == nil else { return }
        dragGhost = MenuDragGhost.begin(in: window,
            icon: MenuDragGhost.iconImage(icon.icon, appearance: window.effectiveAppearance),
            title: preset.name, at: point, followsPointer: true, onEnd: { [weak self] in
                guard let self else { return }
                dragGhost = nil
                alphaValue = unavailableOpacity
            })
        if dragGhost != nil { alphaValue = 0.35 }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if operation.isEmpty { dragGhost?.cancel() }
    }
}
