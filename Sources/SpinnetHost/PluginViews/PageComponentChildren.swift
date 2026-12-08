import AppKit
import SpinnetCore

/// Reconciles only siblings. Holding the same view for an ID preserves native
/// text editing, scroll position, focus and running indicators across answers.
final class PageComponentChildren {
    private let model: PluginPageModel
    private let onSizeChange: () -> Void
    private var byID: [String: PageComponentContentView] = [:]
    private(set) var views: [PageComponentContentView] = []

    init(model: PluginPageModel, onSizeChange: @escaping () -> Void) {
        self.model = model
        self.onSizeChange = onSizeChange
    }

    func update(_ components: [PluginPageComponent], in parent: NSView,
                overrides: [PluginPageTextOverride] = [], fillsCard: Bool = false) {
        let kinds = Dictionary(uniqueKeysWithValues: components.map { ($0.id, $0.kind) })
        for id in byID.keys.filter({ kinds[$0] != byID[$0]?.kind }) {
            byID.removeValue(forKey: id)?.removeFromSuperview()
        }
        views = components.map { component in
            let view = byID[component.id] ?? PageComponentContentView(component, model: model, onSizeChange: onSizeChange)
            if view.superview !== parent {
                parent.addSubview(view)
                byID[component.id] = view
            }
            view.update(component, overrides: overrides, fillsCard: fillsCard)
            return view
        }
        parent.setAccessibilityChildren(views)
    }

    func removeAll() {
        for view in views { view.removeFromSuperview() }
        views.removeAll()
        byID.removeAll()
    }
}
