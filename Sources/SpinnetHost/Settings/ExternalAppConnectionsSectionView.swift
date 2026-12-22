import AppKit
import SpinnetCore

final class ExternalAppConnectionsSectionView: PluginSheetStack {
    private let model: ExternalAppConnectionsModel
    private let heading = pluginSheetLabel(localized("App Connections"), .headline)
    private let note = pluginSheetLabel(localized("Connect checks the App's read-only interface. It does not start the App or perform an Action."),
                                        .caption, color: .secondaryLabelColor)
    private var rows: [String: ConnectionRow] = [:]

    init(model: ExternalAppConnectionsModel) {
        self.model = model
        super.init(spacing: 12, padding: Self.disclosurePadding, fill: Self.disclosureFill, radius: 12)
        observe(model)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSApplication.didBecomeActiveNotification, object: nil)
        if window != nil {
            center.addObserver(self, selector: #selector(refresh), name: NSApplication.didBecomeActiveNotification, object: nil)
            refresh()
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window, newWindow !== window { model.close() }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc func refresh() {
        guard !isHiddenOrHasHiddenAncestor else { return }
        model.refresh()
    }

    override func applyModelState() {
        let content: [NSView] = model.rows.map { row in
            let view = rows[row.id] ?? ConnectionRow(name: row.check.interface.name, status: row.status) { [model] in
                model.connect(row.id)
            }
            rows[row.id] = view
            view.update(row.status)
            return view
        }
        replaceItems([heading] + content + [note])
    }

    final class ConnectionRow: PluginSheetStack {
        private let name: String
        private let connect: PluginSheetButton
        private let progress = ConnectionProgressIndicator()
        private let message = pluginSheetLabel("", .caption, color: .secondaryLabelColor)
        private let automation = PluginSheetButton(localized("Open Automation Settings…")) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        }

        init(name: String, status: ExternalAppConnectionStatus, connect: @escaping () -> Void) {
            self.name = name
            self.connect = PluginSheetButton(localized("Connect \(name)"), action: connect)
            super.init(spacing: 4)
            progress.style = .spinning
            progress.controlSize = .small
            progress.isDisplayedWhenStopped = true
            replaceItems([
                PluginSheetRow([pluginSheetLabel(name, .subheadlineEmphasis), PluginSheetRow.spacer(), progress, self.connect]),
                message, automation
            ])
            update(status)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func update(_ status: ExternalAppConnectionStatus) {
            progress.isHidden = status != .busy
            if status == .busy { progress.startAnimation(nil) } else { progress.stopAnimation(nil) }
            connect.isHidden = status == .busy || status.isConnected
            connect.isEnabled = status != .notInstalled && status != .capabilityDenied && status != .ownerInvalid
            automation.isHidden = status != .permissionDenied
            message.attributedText = NSAttributedString(string: status.settingsMessage(for: name),
                                                       attributes: [.font: PluginSheetTypography.caption.font])
            invalidateSheetLayout()
        }
    }
}


private final class ConnectionProgressIndicator: NSProgressIndicator {
    private let nativeStatus = NSAccessibilityElement()

    override func accessibilityChildren() -> [Any]? {
        var ancestor = superview
        while let view = ancestor {
            if view is ExternalAppConnectionsSectionView { return [] }
            ancestor = view.superview
        }
        nativeStatus.setAccessibilityRole(.busyIndicator)
        nativeStatus.setAccessibilityValue(1)
        nativeStatus.setAccessibilityFrame(settingsAccessibilityFrame)
        nativeStatus.setAccessibilityParent(self)
        return [nativeStatus]
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .busyIndicator }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.busyIndicator.rawValue
        case .value: return NSNumber(value: 0)
        case .children: return accessibilityChildren()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
