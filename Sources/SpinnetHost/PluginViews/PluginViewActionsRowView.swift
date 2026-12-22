import AppKit
import SpinnetCore

final class PluginViewActionsRowView: PageLayoutView {
    private struct Item: Equatable {
        let action: PluginViewAction
        let label: String
        let target: String?
        let isDefault: Bool
    }

    private let model: PluginViewModel
    /// DESIGN.md, Button: adjacent buttons sit 8 apart.
    static let buttonSpacing = HostStyle.Settings.Space.s2
    private let flow = HostFlowView(spacing: PluginViewActionsRowView.buttonSpacing)
    private var items: [Item] = []
    private var shortcuts: [(PluginViewShortcut, PluginActionButton)] = []

    init(model: PluginViewModel) {
        self.model = model
        super.init()
        addSubview(flow)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update() {
        let items = model.description.actions.enumerated().map { index, action in
            Item(action: action, label: model.actionLabel(action), target: model.insertionTargetLabel(of: action),
                 isDefault: index == 0 && action.shortcut == nil && model.description.form == nil)
        }
        isHidden = items.isEmpty
        guard items != self.items else { return }
        self.items = items
        shortcuts.removeAll()
        for view in flow.arrangedSubviews { flow.removeArrangedSubview(view) }
        for item in items {
            let shortcut = item.action.shortcut
            let button = PluginActionButton(title: item.action.title, target: item.target,
                                            shortcutChip: shortcut?.displayText, prominent: item.isDefault) { [weak model] in
                model?.choose(item.action)
            }
            button.toolTip = shortcut.map { "\(item.label) (\($0.displayText))" } ?? item.label
            button.setAccessibilityHelp(shortcut?.displayText)
            button.setAccessibilityLabel(item.label)
            // AppKit draws only the unmodified default action as the window's default.
            if item.isDefault { button.keyEquivalent = "\r" }
            if let shortcut { shortcuts.append((shortcut, button)) }
            flow.addArrangedSubview(button)
        }
        invalidatePageLayout()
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

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !isHiddenOrHasHiddenAncestor else { return false }
        if let (_, button) = shortcuts.first(where: { $0.0.matches(event) }) {
            if !event.isARepeat { button.performClick(nil) }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension PluginViewShortcut {
    func matches(_ event: NSEvent) -> Bool {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        let significant: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
        guard flags == event.modifierFlags.intersection(significant),
              let chars = event.charactersIgnoringModifiers?.lowercased() else { return false }
        if key == "return" { return chars == "\r" || chars == "\u{03}" }
        return chars == key.lowercased()
    }
}
