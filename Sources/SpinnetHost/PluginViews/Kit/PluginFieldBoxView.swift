import AppKit
import QuartzCore
import SpinnetCore

/// SwiftUI's PluginFieldBox: the box behind a field, with the field radius
/// (continuous).
/// - Fill: the quiet fill, or the accent at 0.12 (0.18 in Dark) while the
///   Plugin reports a status.
/// - A 1-point border of the label colour at 0.4 under Increase Contrast.
/// - While focused among several fields, a 3-point focus ring of the accent
///   (or the status accent) at 0.45, 3 points outside the box.
/// A change of accent fades over 0.18 s (ease-in-out); focus moves with
/// HostMotion.settle. Not an accessibility element.
final class PluginFieldBoxView: HostView {
    var accent: PluginViewAccent? {
        didSet {
            guard oldValue != accent else { return }
            let previousFill = (layer?.presentation() ?? layer)?.backgroundColor
            let previousRing = (ring.presentation() ?? ring).strokeColor
            refreshLayerColors()
            if window != nil, let layer {
                animateColor(on: layer, key: "backgroundColor", from: previousFill)
                animateColor(on: ring, key: "strokeColor", from: previousRing)
            }
        }
    }

    var focused: Bool { didSet { updateRing() } }
    /// Off for a search field and for a view's only field, where the caret
    /// says enough (DESIGN.md, "Fields").
    var ringsWhenFocused = true { didSet { updateRing() } }
    var showsRing: Bool { focused && ringsWhenFocused }

    private func updateRing() {
        let opacity: Float = showsRing ? 1 : 0
        guard ring.opacity != opacity else { return }
        let previous = (ring.presentation() ?? ring).opacity
        withoutLayerActions { ring.opacity = opacity }
        if window != nil, let animation = HostMotion.settle.animation(keyPath: "opacity") as? CABasicAnimation {
            animation.fromValue = previous
            ring.add(animation, forKey: "opacity")
        }
    }

    private let ringView = PluginFieldFocusRing()
    private var ring: CAShapeLayer { ringView.stroke }
    private let ringOutset: CGFloat = 4.5

    init(accent: PluginViewAccent? = nil, focused: Bool = false) {
        self.accent = accent
        self.focused = focused
        super.init()
        // The ring is a sibling, so the box's bounds do not clip it during
        // offscreen drawing. Allocate 4.5 points around the box in its
        // container to keep the stroke inside any ancestor's clip.
        layer?.cornerRadius = PluginUIStyle.fieldRadius
        layer?.cornerCurve = .continuous
        ring.opacity = focused ? 1 : 0
        ringView.setAccessibilityElement(false)
        setAccessibilityElement(false)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toSuperview newSuperview: NSView?) {
        ringView.removeFromSuperview()
        super.viewWillMove(toSuperview: newSuperview)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        superview?.addSubview(ringView, positioned: .below, relativeTo: self)
        positionRing()
    }

    override var frame: NSRect {
        didSet { positionRing() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        positionRing()
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        positionRing()
    }

    override var isHidden: Bool {
        didSet { ringView.isHidden = isHidden }
    }

    override func viewDidChangeEffectiveAppearance() {
        layer?.removeAnimation(forKey: "backgroundColor")
        ring.removeAnimation(forKey: "strokeColor")
        super.viewDidChangeEffectiveAppearance()
    }

    private func positionRing() {
        ringView.frame = frame.insetBy(dx: -ringOutset, dy: -ringOutset)
        ringView.updatePath()
    }

    override func updateLayerColors() {
        let dark = effectiveAppearance.isDark
        let fill = accent.map { HostStyle.faded($0.nsColor, dark ? 0.18 : 0.13) } ?? PluginUIStyle.quietFill(dark: dark)
        withoutLayerActions {
            layer?.backgroundColor = fill.cgColor
            layer?.borderWidth = HostStyle.increaseContrast ? 1 : 0
            layer?.borderColor = HostStyle.quietFill(0.4).cgColor
            ring.strokeColor = HostStyle.faded(accent?.nsColor ?? HostStyle.accent, 0.45).cgColor
        }
    }

    private func animateColor(on layer: CALayer, key: String, from color: CGColor?) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = color
        animation.duration = 0.18
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: key)
    }

    private func withoutLayerActions(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }
}

private final class PluginFieldFocusRing: HostView {
    let stroke = CAShapeLayer()

    override init() {
        super.init()
        stroke.fillColor = nil
        stroke.lineWidth = 3
        layer?.addSublayer(stroke)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func updatePath() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stroke.frame = bounds
        stroke.path = outline
        CATransaction.commit()
    }

    private var outline: CGPath {
        // Stroke the continuous corner on its centre line. A CALayer
        // border fills a whole pixel at the inside half-point edge.
        let rect = bounds.insetBy(dx: stroke.lineWidth / 2, dy: stroke.lineWidth / 2)
        let radius = min(PluginUIStyle.fieldRadius + 3, min(rect.width, rect.height) / 2.177)
        guard radius > 0 else { return CGPath(rect: rect, transform: nil) }
        let horizontal = min(1.5287, rect.width / (2 * radius))
        let vertical = min(1.5287, rect.height / (2 * radius))
        let path = CGMutablePath()
        // The same three curves as HostToastChip's continuous outline.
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
            path.addCurve(to: point(0.6699, 0.0655), control1: point(1.0885, 0), control2: point(0.8684, 0))
            path.addCurve(to: point(0.0655, 0.6699), control1: point(0.3728, 0.1691), control2: point(0.1691, 0.3728))
            path.addCurve(to: point(0, entersHorizontally ? vertical : horizontal),
                          control1: point(0, 0.8684), control2: point(0, 1.0885))
        }
        path.closeSubpath()
        return path
    }
}
