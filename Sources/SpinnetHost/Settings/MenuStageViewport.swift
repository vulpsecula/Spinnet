import AppKit
import SpinnetWindowing

final class MenuStageViewport: PluginLibraryLayout {
    private var horizontal: ClosedRange<CGFloat> = 0...0
    private var vertical: ClosedRange<CGFloat> = 0...0
    private var offset: CGPoint = .zero
    private var dragStart: (pointer: NSPoint, offset: NSPoint)?
    private var baseFrame: CGRect = .zero
    private weak var preview: MenuEditorStageView?

    var canPan: Bool { horizontal != 0...0 || vertical != 0...0 }

    func showPreview(_ stage: MenuEditorStageView, centredAt centre: CGPoint, aboveHint bottom: CGFloat) {
        let extent = stage.menuView.previewExtent
        let side = ceil(2 * max(-extent.minX, extent.maxX, -extent.minY, extent.maxY))
        let couldPan = canPan
        preview = stage
        baseFrame = NSRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
        let content = extent.offsetBy(dx: centre.x, dy: centre.y)
        horizontal = min(0, bounds.width - content.maxX)...max(0, -content.minX)
        vertical = min(0, bottom - content.maxY)...max(0, -content.minY)
        if couldPan != canPan {
            dragStart = nil
            window?.invalidateCursorRects(for: self)
        }
        move(to: offset)
    }

    func clearPreview() {
        preview = nil
        horizontal = 0...0
        vertical = 0...0
        offset = .zero
        dragStart = nil
        window?.invalidateCursorRects(for: self)
    }

    private func move(to point: CGPoint) {
        guard let preview else { return }
        offset.x = min(max(point.x, horizontal.lowerBound), horizontal.upperBound)
        offset.y = min(max(point.y, vertical.lowerBound), vertical.upperBound)
        var frame = baseFrame
        frame.origin = CGPoint(x: pixelRounded(frame.minX + offset.x), y: pixelRounded(frame.minY + offset.y))
        preview.frame = frame
        // Keep the sampled wallpaper fixed while the glass moves over it.
        preview.backdrop = .init(size: bounds.size, origin: CGPoint(x: -frame.minX, y: -frame.minY),
                                 dark: effectiveAppearance.isDark)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return canPan ? self : hit
    }

    override var mouseDownCanMoveWindow: Bool { !canPan && super.mouseDownCanMoveWindow }

    override func resetCursorRects() {
        if canPan { addDragCursorRect(isDragging: dragStart != nil) }
    }

    override func mouseDown(with event: NSEvent) {
        guard canPan else { super.mouseDown(with: event); return }
        dragStart = (convert(event.locationInWindow, from: nil), offset)
        HostSystemInput.setCursor(.closedHand)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { super.mouseDragged(with: event); return }
        let pointer = convert(event.locationInWindow, from: nil)
        move(to: CGPoint(x: dragStart.offset.x + pointer.x - dragStart.pointer.x,
                         y: dragStart.offset.y + pointer.y - dragStart.pointer.y))
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStart != nil else { super.mouseUp(with: event); return }
        dragStart = nil
        window?.invalidateCursorRects(for: self)
    }
}
