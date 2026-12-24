import AppKit
import SpinnetCore

/// The Plugin View's setting controls, after the Fields board. Choices sit
/// two to a line at equal widths, each under its title; two choices that
/// swap share a line with a 28-point round swap button between them, on
/// centred on the pop-ups' line. Toggles follow in a flow of checkboxes. Lines are 12
/// apart, and things on a line 8 apart.
final class PluginViewSettingsRowView: PageLayoutView {
    private struct Descriptor: Equatable {
        let control: PluginViewSettingControl
        let swapLabel: String?
    }

    private enum Entry {
        case toggle(PluginViewSettingControl, PluginViewSettingCheckBox)
        case choice(PluginViewSettingControl, PluginViewSettingPickerView)
    }

    /// One line: up to two choices, with the swap between them when they
    /// swap, or a flow of toggles.
    private enum Line {
        case choices([PluginViewSettingPickerView], swap: PluginViewSymbolButton?)
        case toggles(HostFlowView)
    }

    static let lineSpacing: CGFloat = PluginUIStyle.formRowSpacing
    static let itemSpacing: CGFloat = PluginUIStyle.rowSpacing
    static let swapSide: CGFloat = 28

    private let model: PluginViewModel
    private var descriptors: [Descriptor] = []
    private var entries: [Entry] = []
    private var lines: [Line] = []

    init(model: PluginViewModel) {
        self.model = model
        super.init()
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
        lines.removeAll()
        for view in subviews { view.removeFromSuperview() }
        var pending: [PluginViewSettingPickerView] = []
        var pendingSwap: PluginViewSymbolButton?
        var toggles: HostFlowView?
        func closeChoices() {
            if !pending.isEmpty { lines.append(.choices(pending, swap: pendingSwap)) }
            pending = []
            pendingSwap = nil
        }
        for item in items {
            let control = item.control
            switch control.kind {
            case .toggle:
                closeChoices()
                let box = PluginViewSettingCheckBox(title: control.title) { [weak model] isOn in
                    model?.changeSetting(control, to: .bool(isOn))
                }
                entries.append(.toggle(control, box))
                if toggles == nil {
                    let flow = HostFlowView(spacing: 12)
                    addSubview(flow)
                    lines.append(.toggles(flow))
                    toggles = flow
                }
                toggles?.addArrangedSubview(box)
            default:
                toggles = nil
                // A choice that swaps starts a line of its own with its partner.
                // (Its partner always follows it, PluginViewDescription checks.)
                if item.swapLabel != nil || pending.count == 2 { closeChoices() }
                let picker = PluginViewSettingPickerView(title: control.title, choices: control.choices) { [weak model] value in
                    model?.changeSetting(control, to: .string(value))
                }
                entries.append(.choice(control, picker))
                addSubview(picker)
                pending.append(picker)
                if let swapLabel = item.swapLabel {
                    let button = PluginViewSymbolButton(icon: .arrowsLeftRight, side: Self.swapSide, glyphSize: 15, onGlass: true,
                                                        help: swapLabel, accessibilityLabel: swapLabel) { [weak model] in
                        model?.swapSettings(control)
                    }
                    addSubview(button)
                    pendingSwap = button
                }
            }
        }
        closeChoices()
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
        return NSSize(width: width, height: arrange(width: width, placing: false))
    }

    override func layout() {
        super.layout()
        _ = arrange(width: bounds.width, placing: true)
    }

    private func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        var y: CGFloat = 0
        for (index, line) in lines.enumerated() {
            if index > 0 { y += Self.lineSpacing }
            switch line {
            case .choices(let pickers, let swap):
                let gaps = CGFloat(pickers.count - 1) * Self.itemSpacing
                    + (swap == nil ? 0 : Self.swapSide + Self.itemSpacing)
                // Two choices always halve the line; a lone one keeps half
                // of it, so lone choices line up with paired ones.
                let columns = CGFloat(max(2, pickers.count))
                let pickerWidth = max(1, pixelRounded((width - (columns == 2 && swap == nil ? Self.itemSpacing : gaps)) / columns))
                let height = pickers.map { $0.size(forWidth: pickerWidth).height }.max() ?? 0
                if placing {
                    var x: CGFloat = 0
                    for (position, picker) in pickers.enumerated() {
                        place(picker, x: x, y: y, size: NSSize(width: pickerWidth, height: height))
                        x += pickerWidth + Self.itemSpacing
                        if position == 0, let swap {
                            // Centred on the pop-ups' line.
                            let popUpMid = y + height - picker.popUpHeight / 2
                            place(swap, x: x, y: pixelRounded(popUpMid - Self.swapSide / 2),
                                  size: NSSize(width: Self.swapSide, height: Self.swapSide))
                            x += Self.swapSide + Self.itemSpacing
                        }
                    }
                    if swap != nil, pickers.count == 2 {
                        // The second picker ends at the line's end.
                        place(pickers[1], x: width - pickerWidth, y: y, size: NSSize(width: pickerWidth, height: height))
                    }
                }
                y += height
            case .toggles(let flow):
                flow.setFrameSize(NSSize(width: width, height: flow.frame.height))
                let height = flow.intrinsicContentSize.height
                if placing { place(flow, y: y, size: NSSize(width: width, height: height)) }
                y += height
            }
        }
        return y
    }
}
