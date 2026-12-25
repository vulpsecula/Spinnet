import AppKit

final class PluginViewComponentView: PageLayoutView {
    private let model: PluginViewModel
    private let fill: PluginPanelFill
    private let announce: (String) -> Void
    private let header = PluginFrameTitleBarView()
    private let progress = HostLabel(style: HostStyle.TextStyle.secondary, color: .secondaryLabelColor)
    private let settings: PluginViewSettingsRowView
    private let error = PluginFrameErrorBannerView()
    private let form: PluginViewFormView
    private let detail: PluginViewDetailView
    private let actions: PluginViewActionsRowView
    private let target = PluginFrameTargetLineView()
    private let toast = PluginFrameToastView()
    private var lastError: String?
    private var lastToast: String?
    private var updated = false

    init(model: PluginViewModel, fill: PluginPanelFill, announce: @escaping (String) -> Void = PluginViewComponentView.announce) {
        self.model = model
        self.fill = fill
        self.announce = announce
        settings = PluginViewSettingsRowView(model: model)
        form = PluginViewFormView(model: model)
        detail = PluginViewDetailView(model: model)
        actions = PluginViewActionsRowView(model: model)
        super.init()
        preferredWidth = PluginViewPanelWindow.width
        for child in [header, progress, settings, error, form, detail, actions, target, toast] as [NSView] {
            addSubview(child)
        }
        updateHostEnvironment { $0.pluginOpenURL = { [weak model] in model?.open($0) } }
        observe(model)
        observe(fill)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        header.update(title: model.title, subtitle: model.description.subtitle, isPinned: model.isPinned,
                      togglePin: { [weak model] in model?.isPinned.toggle() }, close: { [weak model] in model?.close() },
                      isBusy: model.isBusy,
                      operationBusy: model.isPerformingOperation ? model.operationProgress ?? PluginViewModel.operationBusyLabel : nil)
        progress.text = model.operationProgress ?? ""
        progress.isHidden = model.operationProgress == nil
        error.isHidden = model.error == nil
        if let message = model.error?.message {
            error.update(message: message, guidance: model.repairRoute?.localizedGuidance,
                         repairTitle: model.repairRoute?.localizedTitle, repair: { [weak model] in model?.repair() })
        }
        settings.update()
        form.update()
        detail.update()
        actions.update()
        target.update(text: model.insertionTargetLine, app: model.insertionTargetApp)
        toast.update(model.toast, animated: updated && window != nil)
        if updated, window != nil {
            if let text = model.toast, text != lastToast { announce(text) }
            if model.showsInsertionTargets, let text = model.error?.message, text != lastError { announce(text) }
        }
        lastToast = model.toast
        lastError = model.error?.message
        updated = true
        setAccessibilityChildren([header, progress, settings, error, form, detail, actions, target, toast].filter { !$0.isHidden })
        invalidatePageLayout()
        superview?.needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { form.installInitialFocus(in: window) }
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        NSSize(width: width, height: pixelRounded(arrange(width: width, availableHeight: nil, placing: false), .up))
    }

    override func layout() {
        super.layout()
        let fills = fill.fillsPanel
        let width = fills && bounds.width > 0 ? bounds.width : preferredWidth
        let natural = arrange(width: width, availableHeight: fills ? bounds.height : nil, placing: true)
        let size = NSSize(width: width, height: pixelRounded(natural, .up))
        // SwiftUI's PluginViewContent does not emit PluginPanelMinimumHeightKey,
        // so PluginPanelRoot never calls fill.onMinimumHeight (default 0).
        fill.reportLayout(contentSize: size, minimumHeight: 0)
    }

    /// DESIGN.md, Host panels: no box around the content. The error banner
    /// and the detail card are surfaces 8 in; the busy text, setting
    /// controls, form and actions sit 16 in.
    private func arrange(width: CGFloat, availableHeight: CGFloat?, placing: Bool) -> CGFloat {
        let textLane = PluginUIStyle.textLane
        let surfaceLane = PluginUIStyle.surfaceLane
        let bodyWidth = max(1, width - 2 * textLane)
        let surfaceWidth = max(1, width - 2 * surfaceLane)
        let headerSize = header.size(forWidth: width)
        let targetSize = target.isHidden ? .zero : target.size(forWidth: width)
        var parts: [(view: NSView, size: NSSize, x: CGFloat)] = []
        func add(_ view: NSView, surface: Bool, _ measure: (CGFloat) -> NSSize) {
            guard !view.isHidden else { return }
            parts.append((view, measure(surface ? surfaceWidth : bodyWidth), surface ? surfaceLane : textLane))
        }
        add(progress, surface: false, progress.size(forWidth:))
        add(settings, surface: false, settings.size(forWidth:))
        add(error, surface: true, error.size(forWidth:))
        add(form, surface: false, form.size(forWidth:))
        add(detail, surface: true, detail.size(forWidth:))
        add(actions, surface: false, actions.size(forWidth:))

        let detailNatural = parts.first { $0.view === detail }?.size.height ?? 0
        // Surfaces sit 8 above the foot, text and controls 16.
        let footInset = target.isHidden ? (parts.last.map { $0.x } ?? 0) : 0
        let natural = headerSize.height + parts.map(\.size.height).reduce(0, +)
            + 12 * CGFloat(max(0, parts.count - 1)) + targetSize.height + footInset
        let detailHeight: CGFloat
        let contentHeight: CGFloat
        if !detail.isHidden, let availableHeight {
            let outerWithoutDetail = natural - detailNatural
            detailHeight = max(PluginViewDetailView.minimumViewportHeight, availableHeight - outerWithoutDetail)
            contentHeight = outerWithoutDetail + detailHeight
        } else {
            detailHeight = detailNatural
            contentHeight = natural
        }
        if placing {
            place(header, y: 0, size: headerSize)
            var y = headerSize.height
            for (view, naturalSize, x) in parts {
                var size = naturalSize
                if view === detail { size.height = detailHeight }
                place(view, x: x, y: y, size: size)
                y += size.height + 12
            }
            if !target.isHidden {
                place(target, y: contentHeight - targetSize.height, size: targetSize)
            }
            let size = toast.size(forWidth: width)
            place(toast, x: (width - size.width) / 2, y: (availableHeight ?? contentHeight) - size.height, size: size)
        }
        return natural
    }

    private static func announce(_ text: String) {
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }
}
