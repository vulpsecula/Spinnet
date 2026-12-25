import AppKit
import SpinnetCore

final class PluginPageView: PageLayoutView {
    private let model: PluginPageModel
    private let header = PluginFrameTitleBarView()
    private let progress = HostLabel(style: HostStyle.TextStyle.secondary, color: .secondaryLabelColor)
    private let error = PluginFrameErrorBannerView()
    private let target = PluginFrameTargetLineView()
    private let toast = PluginFrameToastView()
    private let scrolling = PageScrollingView()
    private let document = HostView()
    private let collectionContainer = PageCollectionCardView()
    private var collection: PageCollectionScrollView?
    private var viewport: PageViewportRegionView?
    private var leading: PageComponentChildren!
    private var trailing: PageComponentChildren!
    private var pageID: String?
    private let fill: PluginPanelFill
    private let announce: (String) -> Void
    private var lastError: String?
    private var lastToast: String?
    private var updated = false

    init(model: PluginPageModel, fill: PluginPanelFill, announce: @escaping (String) -> Void = PluginPageView.announce) {
        self.model = model
        self.fill = fill
        self.announce = announce
        super.init()
        preferredWidth = PluginViewPanelWindow.width
        let resized = { [weak self] in self?.invalidatePageLayout(); self?.superview?.needsLayout = true }
        leading = PageComponentChildren(model: model, onSizeChange: resized)
        trailing = PageComponentChildren(model: model, onSizeChange: resized)
        scrolling.documentView = document
        for child in [header, progress, error, collectionContainer, target, toast] as [NSView] {
            addSubview(child)
        }
        collectionContainer.setAccessibilityRole(.group)
        updateHostEnvironment { $0.pluginOpenURL = { [weak model] in model?.open($0) } }
        observe(model)
        observe(fill)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        if pageID != model.page.id {
            leading.removeAll()
            trailing.removeAll()
            clearCollection()
            viewport?.removeFromSuperview()
            viewport = nil
            pageID = model.page.id
        }
        header.update(title: model.title, subtitle: model.page.subtitle, isPinned: model.isPinned,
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
        target.update(text: model.insertionTargetLine, app: model.insertionTargetApp)
        toast.update(model.toast, animated: updated && window != nil)
        if updated {
            if let text = model.toast, text != lastToast { announce(text) }
            if let text = model.error?.message, text != lastError { announce(text) }
        }
        lastToast = model.toast
        lastError = model.error?.message
        updated = true
        updateBody()
        invalidatePageLayout()
        superview?.needsLayout = true
    }

    private static func announce(_ text: String) {
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }

    private func updateBody() {
        let content = model.page.content
        if let spec = model.collection, let index = content.firstIndex(where: { $0.collection != nil }) {
            leading.update(Array(content[..<index]), in: self)
            trailing.update(Array(content[(index + 1)...]), in: self)
            let scroll = collection ?? PageCollectionScrollView(model: model)
            if collection == nil {
                collectionContainer.addSubview(scroll)
                collection = scroll
            }
            scroll.update(spec)
            collectionContainer.setAccessibilityLabel(model.collectionLabel)
            collectionContainer.setAccessibilityElement(true)
            collectionContainer.setAccessibilityChildren([scroll])
        } else {
            clearCollection()
        }
        if collection == nil, case .adaptive(let declaration)? = content.first, let fit = declaration.fit {
            let region = viewport ?? PageViewportRegionView(model: model) { [weak self] in self?.invalidatePageLayout() }
            if viewport == nil {
                addSubview(region)
                viewport = region
            }
            region.update(declaration, fit: fit)
        } else {
            viewport?.removeFromSuperview()
            viewport = nil
        }
        if collection == nil {
            leading.update(viewport == nil ? content : [], in: document)
            trailing.update([], in: self)
        }
        if collection == nil, viewport == nil {
            if scrolling.superview == nil { addSubview(scrolling, positioned: .below, relativeTo: toast) }
        } else {
            scrolling.removeFromSuperview()
        }
        collectionContainer.isHidden = collection == nil
        var readingOrder: [NSView] = [header, progress, error]
        readingOrder.append(contentsOf: leading.views.filter { $0.superview === self })
        if collection == nil { readingOrder.append(viewport ?? scrolling) }
        else { readingOrder.append(collectionContainer) }
        readingOrder.append(contentsOf: trailing.views)
        readingOrder.append(contentsOf: [target, toast])
        setAccessibilityChildren(readingOrder)
    }

    private func clearCollection() {
        collection?.detach()
        collection?.removeFromSuperview()
        collection = nil
    }

    private struct BodyPart {
        let view: NSView
        let size: NSSize
        /// The lane's inset from the panel's sides: 8 for a surface, 16 for
        /// text and controls (DESIGN.md, Host panels).
        let x: CGFloat
        let isSurface: Bool
    }

    /// Whether a top-level component is a surface: a picture, a progress
    /// card or an adaptive card grid. Everything else is text or controls.
    static func isSurface(_ component: PageComponentContentView) -> Bool {
        component.kind == .image || component.kind == .progress || component.kind == .adaptive
    }

    private func arrange(width: CGFloat, height: CGFloat?, placing: Bool) -> (natural: CGFloat, minimum: CGFloat) {
        let textLane = PluginUIStyle.textLane
        let surfaceLane = PluginUIStyle.surfaceLane
        let bodyWidth = max(1, width - 2 * textLane)
        let surfaceWidth = max(1, width - 2 * surfaceLane)
        func part(_ view: PageComponentContentView) -> BodyPart {
            let surface = Self.isSurface(view)
            return BodyPart(view: view, size: view.size(forWidth: surface ? surfaceWidth : bodyWidth),
                            x: surface ? surfaceLane : textLane, isSurface: surface)
        }
        let titleSize = header.size(forWidth: width)
        let targetSize = target.isHidden ? .zero : target.size(forWidth: width)
        var parts: [BodyPart] = []
        if !progress.isHidden {
            parts.append(.init(view: progress, size: progress.size(forWidth: bodyWidth), x: textLane, isSurface: false))
        }
        if !error.isHidden {
            parts.append(.init(view: error, size: error.size(forWidth: surfaceWidth), x: surfaceLane, isSurface: true))
        }
        if collection != nil { parts += leading.views.map(part) }
        for view in leading.views + trailing.views {
            view.showsSurface = Self.isSurface(view)
            view.isTopLevel = true
        }

        // The scrolling document spans the surface lane; text sits 8 further in.
        let documentParts = scrolling.superview == nil ? [] : leading.views.map(part)
        let documentHeight = documentParts.map(\.size.height).reduce(0, +) + CGFloat(max(0, documentParts.count - 1)) * 10
        let scrollingHeight: CGFloat
        let least: CGFloat
        let minimumScrollingHeight: CGFloat
        let region: NSView
        let regionIsSurface: Bool
        let regionX: CGFloat
        if let spec = model.collection, collection != nil {
            scrollingHeight = PageCollectionMetrics.height(of: spec)
            let card = PageCollectionMetrics.cardInsets(of: spec)
            least = PageCollectionMetrics.rowHeight(of: spec)
                + (spec.sections.contains { $0.title != nil } ? PageCollectionMetrics.headerHeight : 0)
                + card.top + card.bottom
            minimumScrollingHeight = PageCollectionMetrics.listRowHeight + card.top + card.bottom
            region = collectionContainer
            // A List's card is a surface; a Grid's tiles sit in the 16 lane.
            regionIsSurface = spec.style == .list
            regionX = regionIsSurface ? surfaceLane : PageCollectionMetrics.gridInset
        } else {
            scrollingHeight = viewport == nil ? min(max(documentHeight, 40), 460) : 460
            least = 40
            minimumScrollingHeight = 40
            region = viewport ?? scrolling
            regionIsSurface = viewport == nil && (documentParts.last?.isSurface ?? false)
            // The scrolling document and an adaptive card grid span the surface lane.
            regionX = surfaceLane
        }

        let after = trailing.views.map(part)
        // Surfaces sit 8 above the foot, text and controls 16.
        let lastIsSurface = after.last?.isSurface ?? regionIsSurface
        let footInset = lastIsSurface ? surfaceLane : textLane
        let outerHeight = titleSize.height + targetSize.height + footInset + CGFloat(parts.count + after.count) * 12
            + (parts + after).map { $0.size.height }.reduce(0, +)
        let regionHeight = height.map { max(minimumScrollingHeight, $0 - outerHeight) } ?? scrollingHeight
        let regionWidth = max(1, width - 2 * regionX)
        parts.append(.init(view: region, size: .init(width: regionWidth, height: regionHeight), x: regionX, isSurface: regionIsSurface))
        parts += after
        let total = outerHeight + regionHeight
        if placing {
            place(header, y: 0, size: titleSize)
            var y = titleSize.height
            for part in parts {
                place(part.view, x: part.x, y: y, size: part.size)
                y += part.size.height + 12
            }
            let card = model.collection.map(PageCollectionMetrics.cardInsets(of:)) ?? NSEdgeInsetsZero
            collectionContainer.showsCard = model.collection?.style == .list
            collection?.frame = NSRect(x: card.left, y: card.top,
                                       width: max(0, collectionContainer.bounds.width - card.left - card.right),
                                       height: max(0, collectionContainer.bounds.height - card.top - card.bottom))
            if scrolling.superview != nil {
                document.setFrameSize(.init(width: surfaceWidth, height: documentHeight))
                var y: CGFloat = 0
                for part in documentParts {
                    place(part.view, x: part.x - surfaceLane, y: y, size: part.size)
                    y += part.size.height + 10
                }
            }
            if !target.isHidden { place(target, y: total - targetSize.height, size: targetSize) }
            let toastSize = toast.size(forWidth: width)
            place(toast, x: (width - toastSize.width) / 2, y: (height ?? total) - toastSize.height, size: toastSize)
        }
        return (outerHeight + scrollingHeight, (outerHeight + least).rounded(.up))
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        .init(width: width, height: arrange(width: width, height: nil, placing: false).natural)
    }

    override func layout() {
        super.layout()
        let fills = fill.fillsPanel
        let width = fills ? bounds.width : preferredWidth
        let result = arrange(width: width, height: fills ? bounds.height : nil, placing: true)
        let size = NSSize(width: width, height: result.natural)
        fill.reportLayout(contentSize: size, minimumHeight: result.minimum)
    }
}
