import AppKit
import SpinnetWindowing

enum ClipboardHistoryImageFit: Equatable {
    case whole
    case shortSide
    case actualSize

    private static let longImageRatio: CGFloat = 3

    static func actualSize(of image: NSImage, backingScale: CGFloat) -> NSSize {
        guard let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0, image.size.width > 0 else { return image.size }
        let density = min(max(1, CGFloat(rep.pixelsWide) / image.size.width), max(1, backingScale))
        return NSSize(width: CGFloat(rep.pixelsWide) / density, height: CGFloat(rep.pixelsHigh) / density)
    }

    static func opening(_ image: NSSize, in room: NSSize) -> ClipboardHistoryImageFit {
        if image.width < room.width - 1, image.height < room.height - 1 { return .actualSize }
        let isLong = max(image.width, image.height) > longImageRatio * min(image.width, image.height)
        return isLong ? .shortSide : .whole
    }

    static func room(for image: NSSize, largest: NSSize, smallest: NSSize) -> NSSize {
        guard image.width > 0, image.height > 0 else { return smallest }
        let scale = min(1, opening(image, in: largest).scale(of: image, in: largest))
        return NSSize(width: max(smallest.width, min(largest.width, (image.width * scale).rounded(.up))),
                      height: max(smallest.height, min(largest.height, (image.height * scale).rounded(.up))))
    }

    func scale(of image: NSSize, in room: NSSize) -> CGFloat {
        guard image.width > 0, image.height > 0, room.width > 0, room.height > 0 else { return 1 }
        let width = room.width / image.width, height = room.height / image.height
        switch self {
        case .whole: return min(width, height)
        case .shortSide: return min(1, max(width, height))
        case .actualSize: return 1
        }
    }
}

final class ClipboardHistoryImageScrollView: NSScrollView {
    private static let zoomStep: CGFloat = 1.25
    private let imageSize: NSSize
    private var opening = ClipboardHistoryImageFit.whole
    private(set) var fit: ClipboardHistoryImageFit?
    private var fittedRoom = NSSize.zero
    private var dragStart: (pointer: NSPoint, origin: NSPoint)?
    var onMenu: () -> NSMenu? = { nil }

    init(image: NSImage, actualSize: NSSize) {
        imageSize = actualSize
        super.init(frame: .zero)
        contentView = ClipboardHistoryCenteringClipView()
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        // Always over the image: a scroller beside it would change the room
        // the image was just fitted to.
        scrollerStyle = .overlay
        allowsMagnification = true
        minMagnification = 0.05
        maxMagnification = 16
        drawsBackground = false
        let view = ClipboardHistoryImageDocumentView(frame: NSRect(origin: .zero, size: actualSize))
        view.image = image
        view.animates = true
        view.imageScaling = .scaleAxesIndependently
        view.setAccessibilityLabel(localized("Copied image"))
        documentView = view
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(pinchBegan), name: NSScrollView.willStartLiveMagnifyNotification, object: self)
        center.addObserver(self, selector: #selector(pinchEnded), name: NSScrollView.didEndLiveMagnifyNotification, object: self)
        center.addObserver(self, selector: #selector(scrollerStyleChanged), name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func roomChanged() {
        let room = frame.size
        guard room != fittedRoom, room.width > 0, room.height > 0 else { return }
        if fittedRoom == .zero {
            opening = .opening(imageSize, in: room)
            fit = opening
        }
        fittedRoom = room
        if let fit { magnification = scale(of: fit) }
        window?.invalidateCursorRects(for: self)
    }

    func show(_ fit: ClipboardHistoryImageFit) {
        self.fit = fit
        zoom(to: scale(of: fit), at: visibleCenter)
    }

    func zoomIn() { zoomByHand(to: magnification * Self.zoomStep, at: visibleCenter) }
    func zoomOut() { zoomByHand(to: magnification / Self.zoomStep, at: visibleCenter) }

    private func toggleZoom(at point: NSPoint) {
        if fit == opening {
            fit = nil
            let scale = scale(of: opening)
            zoom(to: scale < 0.99 ? 1 : scale * 2, at: point, animated: true)
        } else {
            fit = opening
            zoom(to: scale(of: opening), at: point, animated: true)
        }
    }

    private func scale(of fit: ClipboardHistoryImageFit) -> CGFloat {
        clamped(fit.scale(of: imageSize, in: frame.size))
    }

    private func clamped(_ scale: CGFloat) -> CGFloat { min(maxMagnification, max(minMagnification, scale)) }

    private func zoomByHand(to scale: CGFloat, at point: NSPoint) {
        fit = nil
        zoom(to: scale, at: point)
    }

    private func zoom(to scale: CGFloat, at point: NSPoint, animated: Bool = false) {
        if animated, !HostStyle.reduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = HostMotion.settle.response
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                // Commit the target now so another gesture starts there while
                // AppKit animates the clip view's bounds.
                context.allowsImplicitAnimation = true
                setMagnification(clamped(scale), centeredAt: point)
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated { self.map { $0.window?.invalidateCursorRects(for: $0) } }
            }
        } else {
            setMagnification(clamped(scale), centeredAt: point)
            window?.invalidateCursorRects(for: self)
        }
    }

    private var visibleCenter: NSPoint { NSPoint(x: contentView.bounds.midX, y: contentView.bounds.midY) }

    @objc private func pinchBegan() { fit = nil }

    @objc private func pinchEnded() {
        let smallest = min(scale(of: opening), scale(of: .whole))
        if magnification <= smallest {
            fit = opening
            zoom(to: scale(of: opening), at: visibleCenter, animated: true)
        }
        window?.invalidateCursorRects(for: self)
    }

    @objc private func scrollerStyleChanged() { scrollerStyle = .overlay }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSScroller ? hit : self
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { true }

    private var isLargerThanRoom: Bool {
        let room = contentView.bounds.size
        return imageSize.width > room.width + 0.5 || imageSize.height > room.height + 0.5
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            toggleZoom(at: contentView.convert(event.locationInWindow, from: nil))
        } else if isLargerThanRoom {
            dragStart = (event.locationInWindow, contentView.bounds.origin)
            HostSystemInput.setCursor(.closedHand)
        } else {
            window?.performDrag(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        // The document is flipped and the window is not.
        let moved = NSPoint(x: event.locationInWindow.x - dragStart.pointer.x, y: event.locationInWindow.y - dragStart.pointer.y)
        let target = NSRect(origin: NSPoint(x: dragStart.origin.x - moved.x / magnification, y: dragStart.origin.y + moved.y / magnification),
                            size: contentView.bounds.size)
        contentView.scroll(to: contentView.constrainBoundsRect(target).origin)
        reflectScrolledClipView(contentView)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStart != nil else { return }
        dragStart = nil
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        if isLargerThanRoom { addDragCursorRect(isDragging: dragStart != nil) }
    }

    override func smartMagnify(with event: NSEvent) {
        toggleZoom(at: contentView.convert(event.locationInWindow, from: nil))
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command) else { return super.scrollWheel(with: event) }
        let amount = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.005 : 0.1)
        guard amount != 0 else { return }
        zoomByHand(to: magnification * exp(amount), at: contentView.convert(event.locationInWindow, from: nil))
    }

    override func menu(for event: NSEvent) -> NSMenu? { onMenu() }
}

private final class ClipboardHistoryImageDocumentView: NSImageView {
    override var isFlipped: Bool { true }
}

final class ClipboardHistoryCenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView?.frame else { return bounds }
        if bounds.width > document.width { bounds.origin.x = (document.width - bounds.width) / 2 }
        if bounds.height > document.height { bounds.origin.y = (document.height - bounds.height) / 2 }
        return bounds
    }
}
