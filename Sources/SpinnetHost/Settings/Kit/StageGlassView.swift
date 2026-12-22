import AppKit

/// SwiftUI's StageGlass: the stage itself, blurred and saturated, cut to a
/// rounded rectangle, under a veil of HostStyle.Chrome.glass(veil), with an
/// inset 1-point top highlight; an opaque fill under Reduce Transparency.
/// It shows exactly the part of the stage behind it.
final class StageGlassView: HostView {
    var cornerRadius: CGFloat { didSet { invalidateStage() } }
    var veil: CGFloat { didSet { invalidateStage() } }
    var blur: CGFloat { didSet { invalidateStage() } }
    var saturation: CGFloat { didSet { invalidateStage() } }

    private let viewport = NSView()
    private let flowing = FlowingStageLayerView()
    private let overlay = GlassOverlay()
    private weak var observedStageSpace: NSView?

    init(cornerRadius: CGFloat, veil: CGFloat, blur: CGFloat = 40, saturation: CGFloat = 1.8) {
        self.cornerRadius = cornerRadius
        self.veil = veil
        self.blur = blur
        self.saturation = saturation
        super.init()
        setAccessibilityElement(false)
        viewport.wantsLayer = true
        viewport.layer?.masksToBounds = true
        viewport.layer?.cornerCurve = .continuous
        viewport.addSubview(flowing)
        addSubview(viewport)
        overlay.glass = self
        addSubview(overlay)
        observeStageDisplayOptions()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func hostEnvironmentDidChange() {
        observePlacement()
        invalidateStage()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observePlacement()
        invalidateStage()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        invalidateStage()
    }
    override func updateLayerColors() { invalidateStage() }

    override func layout() {
        super.layout()
        if observedStageSpace !== hostEnvironment.settingsStageSpace { observePlacement() }
        let stage = hostEnvironment.settingsStage
        viewport.isHidden = !showsVideo(soft: stage.soft)
        viewport.frame = bounds
        viewport.layer?.cornerRadius = cornerRadius
        if !viewport.isHidden {
            let rect = stageRect(size: stage.size)
            flowing.frame = NSRect(x: rect.minX - bounds.minX, y: bounds.maxY - rect.maxY,
                                   width: rect.width, height: rect.height)
            flowing.stage = .init(size: stage.size, dark: effectiveAppearance.isDark,
                                  blur: blur, saturation: saturation)
        }
        overlay.frame = bounds
        overlay.needsDisplay = true
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let stage = hostEnvironment.settingsStage
        guard !HostStyle.reduceTransparency, !showsVideo(soft: stage.soft),
              let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.addPath(Self.outline(in: bounds, radius: cornerRadius))
        context.clip()
        drawSettingsStage(in: stageRect(size: stage.size), soft: stage.soft, blur: blur, saturation: saturation)
        context.restoreGState()
    }

    private func showsVideo(soft: Bool) -> Bool {
        !HostStyle.reduceTransparency && !soft && !FlowingStageLayerView.isStill
    }

    private func stageRect(size: CGSize) -> NSRect {
        guard let space = hostEnvironment.settingsStageSpace else { return NSRect(origin: bounds.origin, size: size) }
        let topLeft = NSPoint(x: space.bounds.minX, y: space.isFlipped ? space.bounds.minY : space.bounds.maxY)
        let origin: NSPoint
        if let stageWindow = space.window, let glassWindow = window, stageWindow !== glassWindow {
            let screenPoint = stageWindow.convertPoint(toScreen: space.convert(topLeft, to: nil))
            origin = convert(glassWindow.convertPoint(fromScreen: screenPoint), from: nil)
        } else {
            origin = convert(topLeft, from: space)
        }
        return NSRect(origin: origin, size: size)
    }

    private func observePlacement() {
        let center = NotificationCenter.default
        let viewChanges = [NSView.frameDidChangeNotification, NSView.boundsDidChangeNotification]
        let windowChanges = [NSWindow.didMoveNotification, NSWindow.didResizeNotification]
        for name in viewChanges + windowChanges { center.removeObserver(self, name: name, object: nil) }
        let space = hostEnvironment.settingsStageSpace
        observedStageSpace = space

        // Watch both branches: a floating panel and the stage can be siblings.
        // Bounds changes also cover scrolling in any enclosing clip view.
        var seen = Set<ObjectIdentifier>()
        for start in [self, space] {
            var ancestor = start
            while let view = ancestor, seen.insert(ObjectIdentifier(view)).inserted {
                view.postsFrameChangedNotifications = true
                view.postsBoundsChangedNotifications = true
                for name in viewChanges {
                    center.addObserver(self, selector: #selector(placementDidChange), name: name, object: view)
                }
                ancestor = view.superview
            }
        }

        if let stageWindow = space?.window, let window, stageWindow !== window {
            for observedWindow in [stageWindow, window] {
                for name in windowChanges {
                    center.addObserver(self, selector: #selector(placementDidChange), name: name, object: observedWindow)
                }
            }
        }
    }

    @objc private func placementDidChange(_ notification: Notification) {
        invalidateStage()
    }

    /// Continuous corners with the straight-edge joins used by the original.
    static func outline(in rect: NSRect, radius: CGFloat) -> CGPath {
        let radius = min(radius, min(rect.width, rect.height) / 2.177)
        guard radius > 0 else { return CGPath(rect: rect, transform: nil) }
        let horizontal = min(1.5287, rect.width / (2 * radius))
        let vertical = min(1.5287, rect.height / (2 * radius))
        let path = CGMutablePath()
        for corner in 0..<4 {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                switch corner {
                case 0: CGPoint(x: rect.maxX - x * radius, y: rect.minY + y * radius)
                case 1: CGPoint(x: rect.maxX - y * radius, y: rect.maxY - x * radius)
                case 2: CGPoint(x: rect.minX + x * radius, y: rect.maxY - y * radius)
                default: CGPoint(x: rect.minX + y * radius, y: rect.minY + x * radius)
                }
            }
            let entersHorizontally = corner.isMultiple(of: 2)
            let start = point(entersHorizontally ? horizontal : vertical, 0)
            if corner == 0 { path.move(to: start) } else { path.addLine(to: start) }
            path.addCurve(to: point(0.6699, 0.0655),
                          control1: point(1.0885, 0), control2: point(0.8684, 0))
            path.addCurve(to: point(0.0655, 0.6699),
                          control1: point(0.3728, 0.1691), control2: point(0.1691, 0.3728))
            path.addCurve(to: point(0, entersHorizontally ? vertical : horizontal),
                          control1: point(0, 0.8684), control2: point(0, 1.0885))
        }
        path.closeSubpath()
        return path
    }

    private final class GlassOverlay: NSView {
        weak var glass: StageGlassView?

        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            guard let glass, let context = NSGraphicsContext.current?.cgContext else { return }
            let opaque = effectiveAppearance.isDark ? HostStyle.opaqueDark : HostStyle.opaqueLight
            let fill = HostStyle.reduceTransparency ? opaque : HostStyle.Chrome.glass(glass.veil)
            context.setFillColor(fill.cgColor)
            context.addPath(StageGlassView.outline(in: bounds, radius: glass.cornerRadius))
            context.fillPath()

            guard bounds.width > 1, bounds.height > 1 else { return }
            let inset = bounds.insetBy(dx: 0.5, dy: 0.5)
            context.saveGState()
            context.addPath(StageGlassView.outline(in: inset, radius: glass.cornerRadius - 0.5))
            context.setLineWidth(1)
            context.replacePathWithStrokedPath()
            context.clip()
            let highlight = HostStyle.Chrome.highlight.cgColor
            if let clear = highlight.copy(alpha: 0),
               let gradient = CGGradient(colorsSpace: nil, colors: [highlight, clear] as CFArray, locations: nil) {
                context.drawLinearGradient(gradient, start: CGPoint(x: bounds.midX, y: bounds.minY),
                                           end: CGPoint(x: bounds.midX, y: bounds.minY + bounds.height * 0.05), options: [])
            }
            context.restoreGState()
        }
    }
}
