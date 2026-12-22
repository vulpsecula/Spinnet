import AppKit
import SpinnetCore
import SpinnetWindowing
import UniformTypeIdentifiers

/// A path field with Choose…. While the chosen item is gone, the
/// Configuration-Fields board replaces the field with one orange box: the
/// warning, "“Exports” is no longer there. Choose a replacement." and
/// Choose Again… inside it.
final class ResourcePathFieldView: PluginSheetRow {
    private let kind: CommandConfigurationFieldKind
    let field: ConfigurationResourceFieldView
    private let button: PluginSheetButton
    private let againButton: PluginSheetButton
    private let missingLabel: PluginSheetSymbolLabel
    let missingBox: PluginSheetStack
    private let onChange: (String) -> Void

    init(kind: CommandConfigurationFieldKind, value: String, onChange: @escaping (String) -> Void) {
        self.kind = kind
        self.onChange = onChange
        field = ConfigurationResourceFieldView(kind: kind, text: value, placeholder: kind.localizedTitle)
        button = PluginSheetButton("", size: .small, action: {})
        againButton = PluginSheetButton(localized("Choose Again…"), size: .small, action: {})
        missingLabel = PluginSheetSymbolLabel("", symbol: "exclamationmark.triangle.fill",
                                              style: HostStyle.TextStyle.secondary, color: Self.missingColor)
        missingBox = PluginSheetStack([PluginSheetRow([(missingLabel, .remaining), (againButton, .ideal)])],
                                      spacing: 0, padding: 8,
                                      fill: HostStyle.faded(Self.missingColor, 0.12), radius: PluginUIStyle.fieldRadius,
                                      fillsWidth: true)
        super.init([(field, .remaining), (button, .ideal), (missingBox, .remaining)])
        field.onChange = { [weak self] in self?.changed($0) }
        for choose in [button, againButton] {
            choose.run = { [weak self] in
                guard let self, let path = chooseConfigurationResource(kind: self.kind) else { return }
                self.updateValue(path)
                self.onChange(path)
            }
        }
        updateValue(value)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    static let missingColor = PluginUIStyle.namedColor(.orange) ?? .systemOrange

    var isShowingMissing: Bool { !missingBox.isHidden }

    func updateValue(_ value: String) {
        field.updateText(value)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let missing = !trimmed.isEmpty && !HostResourceAvailability.resourceExists(kind: kind, value: value)
        field.isHidden = missing
        button.isHidden = missing
        missingBox.isHidden = !missing
        if missing {
            let name = URL(fileURLWithPath: trimmed).deletingPathExtension().lastPathComponent
            missingLabel.text = localized("“\(name)” is no longer there. Choose a replacement.")
        }
        button.title = localized("Choose…")
        button.nameForAccessibility("\(localized("Choose")) \(kind.localizedTitle)")
        button.toolTip = localized("Choose a \(kind.localizedTitle.lowercased(with: HostLocalization.locale))")
        againButton.nameForAccessibility("\(localized("Choose Again")) \(kind.localizedTitle)")
        againButton.toolTip = localized("The previously selected \(kind.localizedTitle.lowercased(with: HostLocalization.locale)) is unavailable. Choose a replacement.")
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private func changed(_ value: String) {
        updateValue(value)
        onChange(value)
    }
}

/// A path's text field, after the Configuration-Fields board: at rest an App
/// shows its own icon and name, a file or folder its symbol and the path
/// from ~, shortened in the middle. While it is edited it holds the path as
/// typed, which is also what VoiceOver reads and what is stored.
final class ConfigurationResourceFieldView: ConfigurationTextFieldView {
    struct Display: Equatable {
        let icon: NSImage?
        let text: String
    }

    private let kind: CommandConfigurationFieldKind

    init(kind: CommandConfigurationFieldKind, text: String, placeholder: String) {
        self.kind = kind
        super.init(text: text, placeholder: placeholder, onChange: { _ in })
        toolTip = nil
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func makeCell(text: String) -> ConfigurationFieldBoxCell { ConfigurationResourceFieldCell(textCell: text) }

    /// AppKit focuses a new window's first text field before showing it. A
    /// field that has a value passes that up, so the sheet opens showing the
    /// App or the shortened path; a click or Tab still edits it.
    override var acceptsFirstResponder: Bool {
        let opening = window.map { !$0.isVisible && $0.firstResponder === $0 } ?? false
        guard !opening || display == nil else { return false }
        return super.acceptsFirstResponder
    }

    /// What the field shows at rest, or nil for text that is not a path.
    var display: Display? {
        let path = (stringValue.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard path.hasPrefix("/") else { return nil }
        if kind == .application {
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            let name = FileManager.default.displayName(atPath: path)
            return Display(icon: NSWorkspace.shared.icon(forFile: path),
                           text: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
        }
        let symbol = NSImage(systemSymbolName: kind == .folder ? "folder" : "doc", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular)
                .applying(.init(paletteColors: [PluginUIStyle.List.secondary])))
        return Display(icon: symbol, text: (path as NSString).abbreviatingWithTildeInPath)
    }
}

private final class ConfigurationResourceFieldCell: ConfigurationFieldBoxCell {
    private static let iconSide: CGFloat = 18

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        guard let field = controlView as? ConfigurationResourceFieldView, field.currentEditor() == nil,
              let display = field.display, let font else {
            return super.drawInterior(withFrame: cellFrame, in: controlView)
        }
        var text = ConfigurationFieldBox.textRect(in: cellFrame, font: font, trailing: trailingInset).insetBy(dx: 2, dy: 0)
        if let icon = display.icon {
            let side = Self.iconSide
            let scale = min(1, side / max(icon.size.width, icon.size.height, 1))
            let size = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
            icon.draw(in: NSRect(x: text.minX + (side - size.width) / 2, y: cellFrame.midY - size.height / 2,
                                 width: size.width, height: size.height),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            let taken = side + HostStyle.Settings.Space.s1
            text.origin.x += taken
            text.size.width = max(0, text.width - taken)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        (display.text as NSString).draw(with: text, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [
            .font: font, .foregroundColor: isEnabled ? NSColor.labelColor : NSColor.disabledControlTextColor,
            .paragraphStyle: paragraph
        ])
    }
}

func chooseConfigurationResource(kind: CommandConfigurationFieldKind) -> String? {
    let panel = HostDialogs.makeOpenPanel()
    panel.allowsMultipleSelection = false
    panel.canChooseFiles = kind != .folder
    panel.canChooseDirectories = kind == .folder
    panel.prompt = localized("Choose")
    if kind == .application {
        panel.allowedContentTypes = [.applicationBundle]
    }
    guard panel.runModal() == .OK else { return nil }
    return panel.url?.path
}
