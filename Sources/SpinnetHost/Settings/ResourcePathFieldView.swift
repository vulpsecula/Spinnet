import AppKit
import SpinnetCore
import SpinnetWindowing
import UniformTypeIdentifiers

final class ResourcePathFieldView: PluginSheetRow {
    private let kind: CommandConfigurationFieldKind
    private let field: ConfigurationTextFieldView
    private let warning: PluginSheetSymbol
    private let button: PluginSheetButton
    private let leadingInset = PluginSheetRow.spacer()
    private let onChange: (String) -> Void

    init(kind: CommandConfigurationFieldKind, value: String, onChange: @escaping (String) -> Void) {
        self.kind = kind
        self.onChange = onChange
        field = ConfigurationTextFieldView(text: value, placeholder: kind.localizedTitle, onChange: { _ in })
        warning = PluginSheetSymbol("exclamationmark.triangle.fill", color: .systemOrange)
        button = PluginSheetButton("", size: .small, action: {})
        let input = PluginSheetRow([(leadingInset, .fixed(20)), (field, .remaining)], spacing: 0)
        super.init([(input, .remaining), (button, .ideal)])
        addSubview(warning)
        warning.accessibilityName = localized("Missing \(kind.localizedTitle)")
        field.onChange = { [weak self] in self?.changed($0) }
        button.run = { [weak self] in
            guard let self, let path = chooseConfigurationResource(kind: self.kind) else { return }
            self.updateValue(path)
            self.onChange(path)
        }
        updateValue(value)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateValue(_ value: String) {
        field.updateText(value)
        let missing = !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !HostResourceAvailability.resourceExists(kind: kind, value: value)
        warning.isHidden = !missing
        leadingInset.isHidden = !missing
        let title = missing ? localized("Choose Again…") : localized("Choose…")
        button.title = title
        button.nameForAccessibility("\(title.replacingOccurrences(of: "…", with: "")) \(kind.localizedTitle)")
        button.toolTip = missing
            ? localized("The previously selected \(kind.localizedTitle.lowercased(with: HostLocalization.locale)) is unavailable. Choose a replacement.")
            : localized("Choose a \(kind.localizedTitle.lowercased(with: HostLocalization.locale))")
        needsLayout = true
    }

    override func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        let height = size(forWidth: width).height
        let path = field.size(forWidth: width).height
        let choose = button.size(forWidth: width).height
        return min(field.firstBaseline(forWidth: width) + (height - path) / 2,
                   button.firstBaseline(forWidth: width) + (height - choose) / 2)
    }

    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []) + (warning.isHidden ? [] : [warning])
    }

    override func layout() {
        super.layout()
        let size = warning.intrinsicContentSize
        warning.frame = NSRect(x: 8, y: pixelRounded((bounds.height - size.height) / 2), width: size.width, height: size.height)
    }

    private func changed(_ value: String) {
        updateValue(value)
        onChange(value)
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
