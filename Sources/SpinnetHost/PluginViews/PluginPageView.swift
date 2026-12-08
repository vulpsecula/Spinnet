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
    private let collectionContainer = PageLayoutView()
    private var collection: PageCollectionScrollView?
    private var viewport: PageViewportRegionView?
    private var leading: PageComponentChildren!
    private var trailing: PageComponentChildren!
    private var pageID: String?
    private let fill: PluginPanelFill
    private let announce: (String) -> Void
    private var lastSize: NSSize?
    private var lastMinimum: CGFloat?
    private var lastError: String?
    private var lastToast: String?
    private var updated = false

    init(model: PluginPageModel, fill: PluginPanelFill, announce: @escaping (String) -> Void = PluginPageContent.announce) {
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
            error.update(message: message, guidance: model.repairRoute?.guidance,
                         repairTitle: model.repairRoute?.title, repair: { [weak model] in model?.repair() })
        }
        target.isHidden = model.insertionTargetLine == nil
        target.text = model.insertionTargetLine ?? ""
        toast.update(model.toast, animated: updated && window != nil)
        if updated {
            if let text = model.toast, text != lastToast { announce(text) }
            if let text = model.error?.message, text != lastError { announce(text) }
        }
        lastToast = model.toast
        lastError = model.error?.message
        updated = true
        updateBody()
        if fill.fillsPanel { lastSize = nil }
        invalidatePageLayout()
        superview?.needsLayout = true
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
    }

    private func arrange(width: CGFloat, height: CGFloat?, placing: Bool) -> (natural: CGFloat, minimum: CGFloat) {
        let bodyWidth = max(1, width - 28)
        let titleSize = header.size(forWidth: width)
        let targetSize = target.isHidden ? .zero : target.size(forWidth: width)
        var parts: [BodyPart] = []
        if !progress.isHidden { parts.append(.init(view: progress, size: progress.size(forWidth: bodyWidth))) }
        if !error.isHidden { parts.append(.init(view: error, size: error.size(forWidth: bodyWidth))) }
        if collection != nil {
            parts += leading.views.map { .init(view: $0, size: $0.size(forWidth: bodyWidth)) }
        }

        let documentSizes = scrolling.superview == nil ? [] : leading.views.map { $0.size(forWidth: bodyWidth) }
        let documentHeight = documentSizes.map(\.height).reduce(0, +) + CGFloat(max(0, documentSizes.count - 1)) * 10
        let scrollingHeight: CGFloat
        let least: CGFloat
        let minimumScrollingHeight: CGFloat
        let region: NSView
        if let spec = model.collection, collection != nil {
            scrollingHeight = PageCollectionView.height(of: spec)
            least = PageCollectionView.rowHeight(of: spec)
                + (spec.sections.contains { $0.title != nil } ? PageCollectionView.headerHeight : 0)
            minimumScrollingHeight = PageCollectionView.listRowHeight
            region = collectionContainer
        } else {
            scrollingHeight = viewport == nil ? min(max(documentHeight, 40), 460) : 460
            least = 40
            minimumScrollingHeight = 40
            region = viewport ?? scrolling
        }

        let after = trailing.views.map { BodyPart(view: $0, size: $0.size(forWidth: bodyWidth)) }
        let outerHeight = titleSize.height + targetSize.height + 20 + CGFloat(parts.count + after.count) * 12
            + (parts + after).map { $0.size.height }.reduce(0, +)
        let regionHeight = height.map { max(minimumScrollingHeight, $0 - outerHeight) } ?? scrollingHeight
        let regionWidth = collection != nil && height == nil ? PageCollectionView.contentWidth : bodyWidth
        parts.append(.init(view: region, size: .init(width: regionWidth, height: regionHeight)))
        parts += after
        let total = outerHeight + regionHeight
        if placing {
            place(header, y: 0, size: titleSize)
            var y = titleSize.height + 6
            for part in parts {
                place(part.view, x: 14, y: y, size: part.size)
                y += part.size.height + 12
            }
            collection?.frame = collectionContainer.bounds
            if scrolling.superview != nil {
                document.setFrameSize(.init(width: bodyWidth, height: documentHeight))
                var y: CGFloat = 0
                for (view, size) in zip(leading.views, documentSizes) {
                    place(view, y: y, size: size)
                    y += size.height + 10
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
        // The callbacks record these measurements. Window changes are queued
        // by PluginViewPanelWindow so they happen after the layout pass.
        if !fills, size != lastSize, let report = fill.onContentSize {
            lastSize = size
            report(size)
        }
        if result.minimum > 0, result.minimum != lastMinimum, let report = fill.onMinimumHeight {
            lastMinimum = result.minimum
            report(result.minimum)
        }
    }
}
