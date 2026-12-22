#if DEBUG
import AppKit

/// The Developer section, last on General in a development build.
final class DeveloperSettingsSectionView: HostView {
    let tools: DeveloperTools
    private let activation: ActivationModel
    private let content = GeneralSettingsStack(spacing: 24)
    private let diagnosticsValues = GeneralSettingsStack()
    private let backgroundStatus = GeneralSettingsSymbolLabel(font: .systemFont(ofSize: 10),
                                                               color: .secondaryLabelColor, spacing: 8)
    private lazy var backgroundFailure = caption("", color: .systemRed, selectable: true)
    private lazy var logFailure = caption(localized("Could not change Task log recording."), color: .systemRed)
    private let notice = GeneralSettingsSymbolLabel(font: .preferredFont(forTextStyle: .caption1),
                                                         color: .secondaryLabelColor, spacing: 8)
    private var reinstall: PluginSheetButton!
    private var remove: PluginSheetButton!
    private var recordLogs: GeneralSettingsToggle!
    private var revealDetail: HostLabel!
    private var revealButton: PluginSheetButton!
    private var appPath: HostLabel!
    private var version: HostLabel!
    private var plugins: HostLabel!
    private var lastBackgroundStatus: DeveloperTools.BackgroundComponentAction?

    init(tools: DeveloperTools, activation: ActivationModel) {
        self.tools = tools
        self.activation = activation
        super.init()
        pinGeneralContent(content)
        backgroundStatus.combineAccessibility = true
        notice.combineAccessibility = true
        let names = DeveloperSettingsSection.accessibleNames
        makeHeader(title: names[0])

        let host = section(localized("Host"))
        let relaunch = addAction(to: host, title: names[1], button: localized("Relaunch"),
                                 detail: tools.canRelaunch
                                     ? localized("Quit and reopen this app bundle.")
                                     : localized("Only a Host running from an app bundle can reopen itself."),
                                 action: tools.relaunch).button
        relaunch.isEnabled = tools.canRelaunch
        host.addRow(divider())
        addAction(to: host, title: names[2], button: localized("Open"),
                  detail: localized("Run the slow and hanging Action fixtures."),
                  action: tools.openLifecycleTestWindow)
        host.addRow(divider())
        reinstall = addAction(to: host, title: names[3], button: localized("Reinstall"),
                              detail: localized("Install this build's privileged background component again, then check that it answers. macOS asks for an administrator. Stops any running Homebrew Task."),
                              action: tools.reinstallBackgroundComponent).button
        host.addRow(divider())
        remove = addAction(to: host, title: names[4], button: localized("Remove"),
                           detail: localized("Stop and delete the installed background component, to test a first install. macOS asks for an administrator."),
                           action: tools.removeBackgroundComponent).button
        host.addRow(footer(backgroundStatus))
        host.addRow(footer(backgroundFailure))

        if activation.isOfficial { makeActivation() }

        let diagnostics = section(localized("Diagnostics"))
        makeLogRow(title: names[5], in: diagnostics)
        diagnostics.addRow(divider())
        appPath = addValue(localized("App"))
        version = addValue(localized("Version"))
        plugins = addValue(localized("Plugins"))
        diagnostics.addRow(diagnosticsValues)
        diagnosticsValues.isHidden = true
        addAction(to: diagnostics, title: names[6], button: localized("Copy"),
                  detail: localized("The app path, version and every loaded Plugin, for an acceptance report.")) { [weak self] in
            self?.run(localized("Diagnostics copied"), tools.copyDiagnostics)
        }
        diagnostics.addRow(divider())
        (revealButton, revealDetail) = addAction(to: diagnostics, title: names[7], button: localized("Reveal in Finder"),
                                                  detail: localized("Spinnet's Application Support folder."),
                                                  action: tools.revealDataFolder)
        diagnostics.addRow(divider())
        addAction(to: diagnostics, title: names[8], button: localized("Copy"),
                  detail: localized("Streams the Host's and its helpers' logs in Terminal.")) { [weak self] in
            self?.run(localized("Log stream command copied"), tools.copyLogStreamCommand)
        }
        notice.isHidden = true
        content.addRow(notice)

        observe(tools)
        observe(activation)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { readDiagnostics() }
    }

    override func applyModelState() {
        recordLogs.isOn = tools.taskLogRecordingEnabled
        logFailure.isHidden = !tools.taskLogRecordingFailed

        let status = tools.backgroundComponent
        guard status != lastBackgroundStatus else { return }
        lastBackgroundStatus = status
        reinstall.isEnabled = status != .working
        remove.isEnabled = status != .working
        backgroundStatus.superview?.isHidden = true
        backgroundFailure.superview?.isHidden = true
        switch status {
        case .idle: break
        case .working:
            showBackgroundStatus(localized("Waiting for macOS…"), symbol: "hourglass")
        case .installed:
            showBackgroundStatus(localized("The background component answers."), symbol: "checkmark.circle.fill")
        case .removed:
            showBackgroundStatus(localized("The background component was removed."), symbol: "checkmark.circle.fill")
        case .failed(let message):
            backgroundFailure.attributedText = captionText(message)
            backgroundFailure.superview?.isHidden = false
        }
    }

    private func showBackgroundStatus(_ message: String, symbol: String) {
        backgroundStatus.setText(message, symbol: symbol)
        backgroundStatus.superview?.isHidden = false
    }

    private func makeHeader(title: String) {
        let header = GeneralSettingsStack(spacing: HostStyle.Settings.Space.s2)
        let heading = systemLabel(title, size: 17, weight: .semibold)
        heading.accessibilityKind = .heading
        // The title style reserves the leading above its description.
        let leading = NSFont.preferredFont(forTextStyle: .title2).leading
        header.addRow(heading, after: 6 + pixelRounded(leading / 2))
        let description = localized("Shortcuts for developing and testing Spinnet. Only development builds have this section.")
        let note = HostLabel(description, style: HostStyle.TextStyle.secondary, color: .secondaryLabelColor)
        note.setAccessibilityLabel(description)
        note.setAccessibilityValue(nil)
        header.addRow(note)
        content.addRow(header)
    }

    private func makeActivation() {
        let section = section(localized("Activation"))
        addAction(to: section, title: localized("End Trial"), button: localized("End Trial"),
                  detail: localized("Move the Trial start back so the Trial has just ended, and make the reminder due at the next launch.")) { [weak self] in
            guard let self else { return }
            run(localized("Trial ended"), activation.endTrial)
        }
        section.addRow(divider())
        addAction(to: section, title: localized("Remove Activation"), button: localized("Remove"),
                  detail: localized("Delete the saved Activation Code from the Keychain.")) { [weak self] in
            guard let self else { return }
            run(localized("Activation removed"), activation.removeActivation)
        }
    }

    private func makeLogRow(title: String, in section: GeneralSettingsStack) {
        let detail = localized("Save up to 20 sanitized lines per Task in TaskLogs in the data folder. Changes affect running Tasks from this development build on their next output or end; enabling can include recent earlier output. Up to 64 files of 64 KiB are kept even after Tasks are cleared.")
        recordLogs = GeneralSettingsToggle(label: title, hint: detail, onChange: tools.setTaskLogRecording)
        let row = GeneralSettingsStack(verticalInset: 12)
        row.addRow(actionContent(title, detail: caption(detail), control: recordLogs), after: 8)
        row.addRow(logFailure)
        section.addRow(row)
    }

    private func run(_ confirmation: String, _ action: () -> Void) {
        action()
        readDiagnostics()
        notice.setText(confirmation, symbol: "checkmark.circle.fill")
        notice.isHidden = false
    }

    private func readDiagnostics() {
        let diagnostics = tools.diagnostics()
        diagnosticsValues.isHidden = false
        appPath.text = diagnostics.appPath
        version.text = "\(diagnostics.version) · \(diagnostics.sourceRevision)"
        let disabled = diagnostics.plugins.filter { !$0.isEnabled }.count
        var parts = [localized("\(diagnostics.plugins.count) loaded")]
        if disabled > 0 { parts.append(localized("\(disabled) disabled")) }
        if !diagnostics.refused.isEmpty { parts.append(localized("\(diagnostics.refused.count) refused")) }
        plugins.text = parts.joined(separator: " · ")
        revealDetail.attributedText = captionText(diagnostics.dataDirectory)
        revealButton.updateHint(diagnostics.dataDirectory)
    }

    private func section(_ title: String) -> GeneralSettingsStack {
        let section = GeneralSettingsStack(spacing: 10)
        let header = systemLabel(title, size: 13, weight: .bold)
        header.accessibilityKind = .heading
        section.addRow(header)
        let card = SettingsCardView()
        let rows = GeneralSettingsStack(horizontalInset: HostStyle.Settings.Space.s4)
        card.contentView.pinGeneralContent(rows)
        section.addRow(card)
        content.addRow(section)
        return rows
    }

    @discardableResult
    private func addAction(to section: GeneralSettingsStack, title: String, button: String, detail: String,
                           action: @escaping () -> Void) -> (button: PluginSheetButton, detail: HostLabel) {
        let control = PluginSheetButton(title: button, label: title, hint: detail, action: action)
        let detailLabel = caption(detail)
        let row = GeneralSettingsStack(verticalInset: 12)
        row.addRow(actionContent(title, detail: detailLabel, control: control))
        section.addRow(row)
        return (control, detailLabel)
    }

    private func actionContent(_ title: String, detail: HostLabel, control: NSControl) -> NSView {
        let text = GeneralSettingsStack(spacing: HostStyle.Settings.subtitleGap)
        text.addRow(systemLabel(title, size: 13, weight: .medium))
        text.addRow(detail)
        let row = HostView()
        control.setContentHuggingPriority(.required, for: .horizontal)
        for child in [text, control] {
            child.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(child)
        }
        let hug = row.heightAnchor.constraint(equalToConstant: 0)
        hug.priority = NSLayoutConstraint.Priority(749)
        let gap = control.leadingAnchor.constraint(equalTo: text.trailingAnchor, constant: 44)
        gap.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([
            hug, gap,
            text.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            text.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            text.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
            text.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor),
            control.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            control.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
            control.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor)
        ])
        return row
    }

    private func addValue(_ title: String) -> HostLabel {
        let row = DeveloperSettingsValueRow(title: title)
        diagnosticsValues.addRow(row)
        diagnosticsValues.addRow(divider())
        return row.value
    }

    private func footer(_ view: NSView) -> NSView {
        let footer = GeneralSettingsStack()
        footer.addRow(view)
        footer.addSpace(12)
        return footer
    }

    private func caption(_ text: String, color: NSColor = .secondaryLabelColor, selectable: Bool = false) -> HostLabel {
        let label = HostLabel(color: color)
        label.attributedText = captionText(text)
        label.isSelectable = selectable
        return label
    }

    private func captionText(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 10)])
    }

    private func systemLabel(_ text: String, size: CGFloat, weight: NSFont.Weight) -> HostLabel {
        let label = HostLabel()
        label.attributedText = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)])
        return label
    }

    private func divider() -> NSView {
        DeveloperSettingsDivider()
    }
}

/// A fixed-width heading and selectable value with a shared first baseline.
private final class DeveloperSettingsValueRow: HostView {
    let value = HostLabel(color: .secondaryLabelColor)
    private let heading = HostLabel()
    private let headingFont = NSFont.systemFont(ofSize: 13, weight: .bold)
    private var headingTop: NSLayoutConstraint!

    init(title: String) {
        super.init()
        heading.attributedText = NSAttributedString(string: title, attributes: [.font: headingFont])
        value.isSelectable = true
        for view in [heading, value] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        headingTop = heading.topAnchor.constraint(equalTo: topAnchor, constant: 12)
        NSLayoutConstraint.activate([
            headingTop,
            heading.leadingAnchor.constraint(equalTo: leadingAnchor),
            heading.widthAnchor.constraint(equalToConstant: 140),
            value.leadingAnchor.constraint(equalTo: heading.trailingAnchor, constant: 20),
            value.trailingAnchor.constraint(equalTo: trailingAnchor),
            value.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            value.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        let valueFont = value.style.nsFont(scale: hostEnvironment.textScale)
        headingTop.constant = 12 + pixelRounded(valueFont.ascender) - pixelRounded(headingFont.ascender)
    }
}

private final class DeveloperSettingsDivider: HostView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        bounds.fill()
    }

    override func updateLayerColors() { needsDisplay = true }
}
#endif
