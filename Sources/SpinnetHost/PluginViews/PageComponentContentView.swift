import AppKit
import SpinnetCore

final class PageComponentContentView: PageLayoutView {
    let kind: PluginPageComponent.Kind
    private let content: NSView
    private let updateContent: (PluginPageComponent, [PluginPageTextOverride], Bool) -> Void

    init(_ component: PluginPageComponent, model: PluginPageModel, onSizeChange: @escaping () -> Void = {}) {
        kind = component.kind
        switch component {
        case .row, .column:
            let view = PageComponentStackView(model: model, horizontal: component.kind == .row, onSizeChange: onSizeChange)
            content = view
            updateContent = { component, overrides, fills in
                switch component {
                case .row(let stack), .column(let stack): view.update(stack, overrides: overrides, fillsCard: fills)
                default: break
                }
            }
        case .adaptive:
            let view = PageAdaptiveComponentView(model: model, onSizeChange: onSizeChange)
            content = view
            updateContent = { component, overrides, _ in
                if case .adaptive(let adaptive) = component { view.update(adaptive, overrides: overrides) }
            }
        case .textField(let field):
            let initial = PageTextField(model: model, field: field, revision: model.textRevisions[field.id] ?? 0)
            let coordinator = initial.makeCoordinator()
            let fieldView = initial.makeView(coordinator: coordinator)
            fieldView.usesPageAccessibility = true
            fieldView.setAccessibilityElement(true)
            let box = PageFieldBoxComponentView(field: fieldView, coordinator: coordinator, multiline: false)
            let titled = PageTitledFieldView(field: box)
            content = titled
            updateContent = { component, _, _ in
                guard case .textField(let field) = component else { return }
                titled.update(title: field.title)
                let spec = PageTextField(model: model, field: field, revision: model.textRevisions[field.id] ?? 0)
                spec.updateView(fieldView, coordinator: coordinator)
                fieldView.pageTitleElement = fieldView.setPageAccessibilityTitle(field.title, using: fieldView.pageTitleElement)
                fieldView.pageHelp = field.status
                box.update(status: field.status, accent: field.accent, focused: model.focused == field.id,
                           amongSeveral: model.hasSeveralTextFields, searches: model.searchField == field.id)
            }
        case .multilineTextField(let field):
            let initial = PageMultilineTextField(model: model, field: field, revision: model.textRevisions[field.id] ?? 0)
            let coordinator = initial.makeCoordinator()
            let fieldView = initial.makeView(coordinator: coordinator)
            let box = PageFieldBoxComponentView(field: fieldView, coordinator: coordinator, multiline: true)
            let titled = PageTitledFieldView(field: box)
            content = titled
            updateContent = { component, _, _ in
                guard case .multilineTextField(let field) = component else { return }
                titled.update(title: field.title)
                let spec = PageMultilineTextField(model: model, field: field, revision: model.textRevisions[field.id] ?? 0)
                spec.updateView(fieldView, coordinator: coordinator)
                box.update(status: field.status, accent: field.accent, focused: model.focused == field.id,
                           amongSeveral: model.hasSeveralTextFields)
            }
        case .choiceField(let field):
            let view = PageChoiceField(model: model, field: field, value: model.choice(of: field.id)).makeView()
            view.usesPageAccessibility = true
            view.setAccessibilityElement(true)
            view.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let titled = PageTitledFieldView(field: view)
            content = titled
            updateContent = { component, _, _ in
                guard case .choiceField(let field) = component else { return }
                titled.update(title: field.title)
                PageChoiceField(model: model, field: field, value: model.choice(of: field.id)).updateView(view)
                view.pageTitleElement = view.setPageAccessibilityTitle(field.title, using: view.pageTitleElement)
            }
        case .toggleField(let field):
            let view = PageToggleField(model: model, field: field, isOn: model.isOn(field.id)).makeView()
            view.usesPageAccessibility = true
            view.setAccessibilityElement(true)
            content = view
            updateContent = { component, _, _ in
                guard case .toggleField(let field) = component else { return }
                PageToggleField(model: model, field: field, isOn: model.isOn(field.id)).updateView(view)
            }
        case .text:
            let view = PageTextComponentView()
            content = view
            updateContent = { component, overrides, fills in
                guard case .text(let text) = component else { return }
                view.update(text, override: overrides.first { $0.id == text.id }, fillsCard: fills, model: model)
            }
        case .actions:
            let view = PageActionGroupView()
            content = view
            updateContent = { component, _, _ in
                if case .actions(_, let actions) = component { view.update(actions, model: model) }
            }
        case .icon:
            let view = PageIconComponentView()
            content = view
            updateContent = { component, _, _ in
                if case .icon(let icon) = component { view.update(icon) }
            }
        case .image:
            let view = PageImageComponentView()
            content = view
            updateContent = { [weak model] component, _, _ in
                guard let model, case .image(let image) = component else { return }
                view.update(image, state: model.imageState(of: image.request)) { [weak model] in model?.retryImage(image.request) }
            }
        case .progress:
            let view = PageProgressComponentView()
            content = view
            updateContent = { component, _, _ in
                if case .progress(let progress) = component { view.update(progress, model: model) }
            }
        case .activityList:
            let view = PluginPageActivityListComponentView(model: model.activityList)
            view.onRowsChanged = onSizeChange
            content = view
            updateContent = { component, _, _ in
                if case .activityList(let activity) = component { view.update(activity) }
            }
        case .collection:
            content = NSView()
            updateContent = { _, _, _ in }
        }
        super.init()
        addSubview(content)
        setAccessibilityChildren([content])
        update(component)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ component: PluginPageComponent, overrides: [PluginPageTextOverride] = [], fillsCard: Bool = false) {
        updateContent(component, overrides, fillsCard)
        isHidden = content.isHidden
        invalidatePageLayout()
    }

    /// A top-level progress becomes a progress card: a surface on the
    /// panel's 8 lane with radius 14, its content 8 in (DESIGN.md, Host
    /// panels). A picture is a surface by itself and takes no card.
    var showsSurface = false {
        didSet {
            guard showsSurface != oldValue else { return }
            refreshLayerColors()
            invalidatePageLayout()
        }
    }

    /// A component placed straight on the page, not inside a row, column
    /// or card: its code block reaches out to the surface lane.
    var isTopLevel = false {
        didSet { (content as? PageTextComponentView)?.codeOutset = isTopLevel ? PluginUIStyle.surfaceLane : 0 }
    }

    private var drawsCard: Bool { showsSurface && kind == .progress }
    private var cardPadding: CGFloat { drawsCard ? PluginUIStyle.surfacePadding : 0 }

    override func updateLayerColors() {
        layer?.cornerRadius = drawsCard ? PluginUIStyle.surfaceRadius : 0
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = drawsCard ? PluginUIStyle.List.card.cgColor : nil
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let padding = cardPadding
        let inner = max(1, width - 2 * padding)
        let size: NSSize
        if let layout = content as? PageLayoutView { size = layout.size(forWidth: inner) }
        else { size = kind == .list || kind == .grid ? .zero : content.intrinsicContentSize }
        guard padding > 0 else { return size }
        return NSSize(width: width, height: size.height + 2 * padding)
    }

    override func controlCentre(forWidth width: CGFloat) -> CGFloat {
        guard cardPadding == 0, let layout = content as? PageLayoutView else { return size(forWidth: width).height / 2 }
        return layout.controlCentre(forWidth: width)
    }

    override func layout() {
        super.layout()
        let padding = cardPadding
        let natural = size(forWidth: bounds.width)
        place(content, x: padding, y: padding,
              size: .init(width: natural.width - 2 * padding, height: bounds.height - 2 * padding))
    }
}
