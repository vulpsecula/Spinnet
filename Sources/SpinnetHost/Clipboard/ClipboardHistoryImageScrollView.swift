import AppKit

/// How large a copied image is drawn, and how much of the screen its window
/// takes. Sizes are in points; a scale of 1 is the image's actual size.
enum ClipboardHistoryImageFit: Equatable {
    /// The whole image, as large as the window allows.
    case whole
    /// The short side fills the window and the long side scrolls: a page-long
    /// screenshot shown whole would be an unreadable strip.
    case shortSide
    case actualSize

    /// An image this many times longer than wide, or wider than long, opens
    /// filling its short side.
    private static let longImageRatio: CGFloat = 3

    /// One image pixel per point, or per screen pixel for an image made for a
    /// Retina display, so a screenshot shows as large as what it was taken of.
    static func actualSize(of image: NSImage, backingScale: CGFloat) -> NSSize {
        guard let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0, image.size.width > 0 else { return image.size }
        let density = min(max(1, CGFloat(rep.pixelsWide) / image.size.width), max(1, backingScale))
        return NSSize(width: CGFloat(rep.pixelsWide) / density, height: CGFloat(rep.pixelsHigh) / density)
    }

    /// How an image opens in `room`: never enlarged, so one smaller than the
    /// window stays sharp in its middle.
    static func opening(_ image: NSSize, in room: NSSize) -> ClipboardHistoryImageFit {
        if image.width < room.width - 1, image.height < room.height - 1 { return .actualSize }
        let isLong = max(image.width, image.height) > longImageRatio * min(image.width, image.height)
        return isLong ? .shortSide : .whole
    }

    /// The room an image asks for: all of it at its actual size, or as much
    /// as `largest` holds.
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

/// An image to look at as Preview and Quick Look show one: pinch, or scroll
/// with ⌘, to zoom at the pointer; double-click to zoom in and back; drag to
/// move around an image larger than the window. Until the user zooms, the
/// image follows the window's size.
final class ClipboardHistoryImageScrollView: NSScrollView {
    private static let zoomStep: CGFloat = 1.25
    private let imageSize: NSSize
    /// How the image opened, which a double-click returns to.
    private var opening = ClipboardHistoryImageFit.whole
    /// Nil once the user has chosen a scale of their own.
    private(set) var fit: ClipboardHistoryImageFit?
    private var fittedRoom = NSSize.zero
    private var dragStart: (pointer: NSPoint, origin: NSPoint)?
    var onMenu: () -> NSMenu? = { nil }

    /// `actualSize` is the image's size at 100%.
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

    // MARK: Scale

    /// Fits the image to the size the view now has, unless the user zoomed.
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

    /// Closer at the double-clicked point, then back to how the image opened.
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
                animator().setMagnification(clamped(scale), centeredAt: point)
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

    /// A pinch past the smallest useful size springs back, as in Photos.
    @objc private func pinchEnded() {
        let smallest = min(scale(of: opening), scale(of: .whole))
        if magnification <= smallest {
            fit = opening
            zoom(to: scale(of: opening), at: visibleCenter, animated: true)
        }
        window?.invalidateCursorRects(for: self)
    }

    @objc private func scrollerStyleChanged() { scrollerStyle = .overlay }

    // MARK: Pointer

    /// Every press lands here, whether on the image or beside it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSScroller ? hit : self
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// A click gives the window the keyboard, for its arrow and zoom keys.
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
            NSCursor.closedHand.set()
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
        if isLargerThanRoom { addCursorRect(bounds, cursor: dragStart == nil ? .openHand : .closedHand) }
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
    /// A long image starts at its top.
    override var isFlipped: Bool { true }
}

/// Keeps an image smaller than the window in its middle rather than its corner.
final class ClipboardHistoryCenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView?.frame else { return bounds }
        if bounds.width > document.width { bounds.origin.x = (document.width - bounds.width) / 2 }
        if bounds.height > document.height { bounds.origin.y = (document.height - bounds.height) / 2 }
        return bounds
    }
}
