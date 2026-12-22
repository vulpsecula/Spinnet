import AppKit
import SpinnetCore

final class ScreenshotSettingsSectionView: PluginSheetStack {
    private let model: ScreenshotSettingsModel
    private let afterCaptureLabel = pluginSheetLabel(localized("After Capture"), .headline)
    private let afterCapture: PluginSheetPopUp
    private let savedFile = PluginSheetStack(spacing: 10)
    private let savedFileTitle = pluginSheetLabel(localized("Saved File"), .headline)
    private let formats: PluginSheetStack
    private let formatChoices = PluginSheetStack(spacing: HostStyle.Settings.Space.s2)
    private var radios: [ScreenshotSettings.FileFormat: FormatRadio] = [:]
    private let folderPath = HostLabel(color: .secondaryLabelColor)
    private let folderRow: PluginSheetRow
    private let note = pluginSheetLabel("", .caption, color: .secondaryLabelColor)
    private var warning: (message: String, view: PluginSheetSymbolLabel)?

    init(model: ScreenshotSettingsModel) {
        self.model = model
        afterCapture = PluginSheetPopUp(titles: ScreenshotSettings.AfterCapture.allCases.map(\.localizedTitle),
                                        label: afterCaptureLabel)
        let choose = PluginSheetButton(localized("Choose…"), action: model.chooseFolder)
        choose.nameForAccessibility(localized("Choose Save Folder"))
        folderRow = PluginSheetRow([
            (HostLabel(localized("Save Folder")), .ideal), (folderPath, .remaining),
            (choose, .ideal)
        ])
        let formatLabel = HostLabel(localized("Format"))
        let formatRow = FormatRow(label: formatLabel, choices: formatChoices)
        formats = PluginSheetStack([formatRow], spacing: 0)
        super.init(spacing: 12, padding: Self.disclosurePadding, fill: Self.disclosureFill, radius: 12)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Screenshot Settings"))

        folderPath.lineLimit = 1
        folderPath.truncationMode = .middle
        afterCapture.spokenTitle = "\(afterCaptureLabel.text), \(afterCaptureLabel.text)"
        afterCapture.onChange = { index in
            let choices = ScreenshotSettings.AfterCapture.allCases
            guard choices.indices.contains(index) else { return }
            model.afterCapture = choices[index]
        }
        let buttons = ScreenshotSettings.FileFormat.allCases.map { format in
            let radio = FormatRadio(format: format) { model.format = format }
            radios[format] = radio
            return radio
        }
        formatChoices.replaceItems(buttons)
        formatChoices.setAccessibilityElement(true)
        formatChoices.setAccessibilityRole(.radioGroup)
        formatChoices.setAccessibilityLabel(localized("Format"))
        replaceItems([afterCaptureLabel, afterCapture, savedFile])
        observe(model)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        // The radio group aligns its first row to the baseline of Format.
        formats.topInset = pixelRounded(max(0, (hostEnvironment.textScale - 1) * 4))
        let options = ScreenshotSettings.AfterCapture.allCases
        afterCapture.selectItem(at: options.firstIndex(of: model.afterCapture) ?? 0)
        for (format, radio) in radios { radio.state = model.format == format ? .on : .off }
        folderPath.text = (model.saveFolder as NSString).abbreviatingWithTildeInPath
        folderPath.setAccessibilityLabel(localized("Save Folder"))
        folderPath.setAccessibilityValue(model.saveFolder)
        var content: [NSView] = [savedFileTitle, formats, folderRow]
        if let message = model.folderProblem {
            if warning?.message != message {
                warning = (message, PluginSheetSymbolLabel(message, symbol: "exclamationmark.triangle", color: .systemOrange))
            }
            if let warning { content.append(warning.view) }
        } else {
            warning = nil
        }
        let explanation = model.afterCapture.saves ? localized("Copied screenshots are always lossless.")
            : localized("Saving is off: screenshots are only copied, losslessly. Choose Save to Folder or Copy and Save to use these.")
        note.attributedText = NSAttributedString(string: explanation, attributes: [.font: PluginSheetTypography.caption.font])
        savedFile.alphaValue = model.afterCapture.saves ? 1 : 0.6
        savedFile.replaceItems(content + [note])
    }

    private final class FormatRow: PluginSheetRow {
        private let label: HostLabel

        init(label: HostLabel, choices: PluginSheetStack) {
            self.label = label
            super.init([(label, .ideal), (choices, .fittingRemaining)], baselineAligned: true)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func layout() {
            super.layout()
            label.frame.origin.y -= pixelRounded(max(0, (hostEnvironment.textScale - 1) * 4))
        }
    }

    private final class FormatRadio: NSButton, PluginSheetMeasuring {
        private let titleLabel: HostLabel
        private let labels: PluginSheetStack
        private let spokenTitle: String
        private let run: () -> Void
        private let labelInset: CGFloat = 21

        init(format: ScreenshotSettings.FileFormat, choose: @escaping () -> Void) {
            let title = HostLabel(format.localizedTitle)
            titleLabel = title
            spokenTitle = "\(format.localizedTitle): \(format.localizedSummary)"
            let summary = pluginSheetLabel(format.localizedSummary, .caption, color: .secondaryLabelColor)
            title.accessibilityKind = .hidden
            summary.accessibilityKind = .hidden
            labels = PluginSheetStack([title, summary], spacing: HostStyle.Settings.subtitleGap)
            run = choose
            super.init(frame: .zero)
            setButtonType(.radio)
            self.title = ""
            target = self
            action = #selector(selectFormat)
            setAccessibilityElement(true)
            setAccessibilityRole(.radioButton)
            setAccessibilityLabel(spokenTitle)
            addSubview(labels)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override var isFlipped: Bool { true }

        func size(forWidth width: CGFloat) -> NSSize {
            let size = labels.size(forWidth: max(1, width - labelInset))
            return NSSize(width: size.width + labelInset, height: size.height)
        }

        func firstBaseline(forWidth width: CGFloat) -> CGFloat {
            labels.firstBaseline(forWidth: max(1, width - labelInset))
        }

        override func draw(_ dirtyRect: NSRect) {
            var frame = bounds
            frame.size.height = titleLabel.frame.height
            cell?.draw(withFrame: frame, in: self)
        }

        override func layout() {
            super.layout()
            labels.frame = NSRect(x: labelInset, y: 0, width: max(0, bounds.width - labelInset), height: bounds.height)
        }

        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .radioButton }
        override func accessibilityLabel() -> String? { "\(spokenTitle), \(spokenTitle)" }
        override func accessibilityTitle() -> String? { nil }
        override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            switch attribute {
            case .description: return accessibilityLabel()
            case .role: return NSAccessibility.Role.radioButton.rawValue
            case .value: return NSNumber(value: state == .on ? 1 : 0)
            case .title: return nil
            case .children: return []
            default: return super.accessibilityAttributeValue(attribute)
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

        @objc private func selectFormat() { run() }
    }
}
