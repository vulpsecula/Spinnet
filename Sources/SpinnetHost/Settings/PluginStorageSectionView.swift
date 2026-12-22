import AppKit

final class PluginStorageSectionView: PluginSheetStack {
    private let model: PluginStorageModel
    private let pluginName: String
    private let alert = HostAlertPresenter()
    private let usage = HostLabel()
    private let clear = PluginSheetButton(localized("Clear Stored Data…"), action: {})
    private let heading = pluginSheetLabel(localized("Stored Data"), .headline)
    private let usageRow: PluginSheetRow
    private let note: HostLabel
    private var failure: (message: String, view: PluginSheetSymbolLabel)?

    init(model: PluginStorageModel, pluginName: String) {
        self.model = model
        self.pluginName = pluginName
        note = pluginSheetLabel(localized("What \(pluginName) keeps for itself between runs. Removing the Plugin deletes it; an update keeps it."),
                                .caption, color: .secondaryLabelColor)
        usageRow = PluginSheetRow([usage, PluginSheetRow.spacer(), clear])
        super.init(spacing: 8, padding: Self.disclosurePadding, fill: Self.disclosureFill, radius: 12)
        clear.run = { [weak self] in self?.confirmClear() }
        clear.nameForAccessibility(localized("Clear Stored Data: \(pluginName)"))
        observe(model)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { refresh() }
    }

    func refresh() { model.refresh() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window, newWindow !== window { alert.update(nil, over: window, action: { _ in }) }
        super.viewWillMove(toWindow: newWindow)
    }

    override func applyModelState() {
        usage.attributedText = NSAttributedString(string: model.usageDescription)
        usage.setAccessibilityValue(localized("Stored Data: \(model.usageDescription)"))
        clear.isEnabled = model.canClear
        var content: [NSView] = [heading, usageRow]
        if let message = model.failure {
            if failure?.message != message {
                failure = (message, PluginSheetSymbolLabel(message, symbol: "exclamationmark.triangle", typography: .caption))
            }
            if let failure { content.append(failure.view) }
        } else {
            failure = nil
        }
        replaceItems(content + [note])
    }

    private func confirmClear() {
        guard model.canClear, let window else { return }
        alert.update(HostAlertContent(
            title: localized("Clear Stored Data for \(pluginName)?"),
            message: localized("\(pluginName) forgets everything it kept for itself. Its settings, access, and Menu Items stay as they are."),
            buttons: [
                .init(title: localized("Clear Stored Data"), role: .destructive, id: "clear"),
                .init(title: localized("Cancel"), role: .cancel, id: "cancel")
            ]
        ), over: window) { [weak self, weak window] id in
            guard let self else { return }
            self.alert.update(nil, over: window, action: { _ in })
            if id == "clear" { self.model.clear() }
        }
    }
}
