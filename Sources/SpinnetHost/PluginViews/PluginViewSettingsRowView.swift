import AppKit
import SpinnetCore

/// The Plugin View's setting controls: a flow of small checkboxes, labeled
/// choice pop-ups, and borderless swap buttons between paired choices.
final class PluginViewSettingsRowView: PageLayoutView {
    private struct Descriptor: Equatable {
        let control: PluginViewSettingControl
        let swapLabel: String?
    }

    private enum Entry {
        case toggle(PluginViewSettingControl, PluginViewSettingCheckBox)
        case choice(PluginViewSettingControl, PluginViewSettingPickerView)
    }

    private let model: PluginViewModel
    private let flow = HostFlowView(spacing: 10)
    private var descriptors: [Descriptor] = []
    private var entries: [Entry] = []

    init(model: PluginViewModel) {
        self.model = model
        super.init()
        addSubview(flow)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update() {
        let next = model.description.settings.map { control in
            Descriptor(control: control, swapLabel: model.swapTarget(of: control).map {
                PluginViewModel.swapLabel(control, with: $0)
            })
        }
        isHidden = next.isEmpty
        if next != descriptors {
            descriptors = next
            rebuild(next)
        }
        syncValues()
        invalidatePageLayout()
    }

    private func rebuild(_ items: [Descriptor]) {
        entries.removeAll()
        for view in flow.arrangedSubviews { flow.removeArrangedSubview(view) }
        for item in items {
            let control = item.control
            switch control.kind {
            case .toggle:
                let box = PluginViewSettingCheckBox(title: control.title) { [weak model] isOn in
                    model?.changeSetting(control, to: .bool(isOn))
                }
                entries.append(.toggle(control, box))
                flow.addArrangedSubview(box)
            default:
                let picker = PluginViewSettingPickerView(title: control.title, choices: control.choices) { [weak model] value in
                    model?.changeSetting(control, to: .string(value))
                }
                entries.append(.choice(control, picker))
                flow.addArrangedSubview(picker)
            }
            if let swapLabel = item.swapLabel {
                let button = PluginViewSymbolButton(symbolName: "arrow.left.arrow.right", pointSize: 10,
                                                    controlSize: .small, layoutSize: NSSize(width: 10, height: 12),
                                                    accessibilitySize: NSSize(width: 10, height: 12),
                                                    tint: nil, help: swapLabel, accessibilityLabel: swapLabel) { [weak model] in
                    model?.swapSettings(control)
                }
                flow.addArrangedSubview(button)
            }
        }
    }

    private func syncValues() {
        for entry in entries {
            switch entry {
            case .toggle(let control, let box):
                let isOn = model.settingValue(control) == .bool(true)
                box.state = isOn ? .on : .off
            case .choice(let control, let picker):
                let value: String
                if case .string(let text) = model.settingValue(control) { value = text } else { value = "" }
                picker.select(value: value)
            }
        }
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        guard !isHidden else { return .zero }
        flow.setFrameSize(NSSize(width: width, height: flow.frame.height))
        return NSSize(width: width, height: flow.intrinsicContentSize.height)
    }

    override func layout() {
        super.layout()
        flow.frame = bounds
    }
}
