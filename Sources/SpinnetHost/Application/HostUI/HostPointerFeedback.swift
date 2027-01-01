import AppKit
import ObjectiveC
import QuartzCore

enum HostFeedbackState: Equatable { case rest, hovered, pressed }

struct HostFeedbackStyle: Equatable {
    enum Tint: Equatable {
        case quiet, round, stage, accent, row, toast(onLightChip: Bool)
        case none
    }

    enum Shape: Equatable {
        case rounded(CGFloat), pill
        case leadingHalf(CGFloat), trailingHalf(CGFloat)
    }

    enum Motion: Equatable { case still, capsule, round }

    var tint: Tint
    var shape: Shape
    var motion: Motion
    var inset = NSSize.zero

    static func quiet(radius: CGFloat = HostStyle.Settings.Radius.sm) -> Self {
        .init(tint: .quiet, shape: .rounded(radius), motion: .capsule)
    }
    static func accent(radius: CGFloat = HostStyle.Settings.Radius.sm) -> Self {
        .init(tint: .accent, shape: .rounded(radius), motion: .capsule)
    }
    static func row(radius: CGFloat = HostStyle.Settings.Radius.sm, inset: NSSize = .zero) -> Self {
        .init(tint: .row, shape: .rounded(radius), motion: .still, inset: inset)
    }
    static let stage = Self(tint: .stage, shape: .rounded(HostStyle.Settings.Radius.lg), motion: .capsule)
    static let round = Self(tint: .round, shape: .pill, motion: .round)
    static let bare = Self(tint: .row, shape: .rounded(HostStyle.Settings.Radius.xs), motion: .still,
                           inset: NSSize(width: -4, height: -4))
    static let link = Self(tint: .none, shape: .rounded(4), motion: .still, inset: NSSize(width: -2, height: -1))

    func color(_ state: HostFeedbackState, dark: Bool) -> NSColor {
        guard state != .rest else { return .clear }
        let pressed = state == .pressed
        func ink(_ light: (CGFloat, CGFloat), _ darkSteps: (CGFloat, CGFloat)) -> NSColor {
            let steps = dark ? darkSteps : light
            return NSColor(white: dark ? 1 : 0, alpha: pressed ? steps.1 : steps.0)
        }
        switch tint {
        case .none: return .clear
        case .quiet: return ink((0.042, 0.084), (0.053, 0.105))
        case .round: return ink((0.042, 0.084), (0.068, 0.136))
        case .row: return ink((0.05, 0.09), (0.05, 0.09))
        case .stage:
            // The veil is solid then, and white would not show on white.
            if HostStyle.reduceTransparency { return ink((0.042, 0.084), (0.089, 0.178)) }
            return NSColor(white: 1, alpha: dark ? (pressed ? 0.178 : 0.089) : (pressed ? 0.389 : 0.194))
        case .accent: return pressed ? NSColor(white: 0, alpha: 0.14) : NSColor(white: 1, alpha: 0.10)
        case .toast(let onLightChip):
            return onLightChip ? NSColor(white: 0, alpha: pressed ? 0.108 : 0.054)
                : NSColor(white: 1, alpha: pressed ? 0.238 : 0.119)
        }
    }
}

/// Lies between a control's fill and its content and takes no events itself.
final class HostPointerFeedback: NSView {
    var style: HostFeedbackStyle { didSet { if style != oldValue { restyle() } } }
    var stateChanged: ((HostFeedbackState) -> Void)?
    private(set) var state = HostFeedbackState.rest
    var pressed = false {
        didSet {
            guard pressed != oldValue else { return }
            // While AppKit tracks a press it holds back the pointer's exit, so a
            // press dragged away would leave the control hovered.
            if !pressed, let type = NSApp?.currentEvent?.type, type == .leftMouseDragged || type == .leftMouseUp {
                hovered = control?.isUnderPointer ?? false
            }
            refresh()
        }
    }

    private weak var control: NSView?
    private weak var moving: NSView?
    private let tracksPointer: Bool
    var hovered = false { didSet { if hovered != oldValue { refresh() } } }
    private var focus: NSKeyValueObservation?

    fileprivate init(_ style: HostFeedbackStyle, control: NSView, moving: NSView, tracksPointer: Bool) {
        self.style = style
        self.control = control
        self.moving = moving
        self.tracksPointer = tracksPointer
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        // AppKit leaves a view without a mask out when a button changes its size.
        autoresizingMask = [.width, .height]
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var focusPath: NSBezierPath {
        let rect = control.map { $0.convert(bounds, from: self) } ?? bounds
        let radius = cornerRadius
        return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }

    private var cornerRadius: CGFloat {
        let limit = min(bounds.width, bounds.height) / 2
        switch style.shape {
        case .pill: return limit
        case .rounded(let radius), .leadingHalf(let radius), .trailingHalf(let radius): return min(radius, limit)
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        fit()
    }

    override func resize(withOldSuperviewSize oldSize: NSSize) { fit() }

    private func fit() {
        guard let superview else { return }
        let rect = superview.bounds.insetBy(dx: min(style.inset.width, superview.bounds.width / 2),
                                            dy: min(style.inset.height, superview.bounds.height / 2))
        if frame != rect { frame = rect }
        withoutLayerActions {
            layer?.cornerRadius = cornerRadius
            switch style.shape {
            case .leadingHalf: layer?.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
            case .trailingHalf: layer?.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
            case .rounded, .pill: break
            }
        }
        if state != .rest { move(animated: false) }
    }

    private func restyle() {
        fit()
        paint(animated: false)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if tracksPointer { trackPointer() }
        letGo()
        NotificationCenter.default.removeObserver(self)
        focus = nil
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: window)
        if let popUp = control as? NSPopUpButton {
            NotificationCenter.default.addObserver(self, selector: #selector(menuWillOpen),
                                                   name: NSPopUpButton.willPopUpNotification, object: popUp)
        }
        focus = window.observe(\.firstResponder, options: [.initial, .new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.focusMoved() }
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        letGo()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint(animated: false)
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    func hold<Result>(_ body: () -> Result) -> Result {
        pressed = true
        defer {
            pressed = false
            hovered = control?.isUnderPointer ?? false
        }
        return body()
    }

    /// For a control that follows the pointer itself: call it from
    /// mouseDown, mouseDragged and mouseUp.
    func follow(_ event: NSEvent) {
        guard let control else { return }
        let inside = control.bounds.contains(control.convert(event.locationInWindow, from: nil))
        pressed = event.type != .leftMouseUp && inside
    }

    private func letGo() {
        hovered = false
        pressed = false
    }

    @objc private func windowVisibilityChanged() {
        if window?.occlusionState.contains(.visible) == false { hovered = false }
    }

    @objc private func menuWillOpen(_ notification: Notification) {
        guard let menu = (control as? NSPopUpButton)?.menu else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(menuClosed),
                                               name: NSMenu.didEndTrackingNotification, object: menu)
        pressed = true
    }

    @objc private func menuClosed(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self, name: NSMenu.didEndTrackingNotification, object: notification.object)
        pressed = false
        hovered = control?.isUnderPointer ?? false
    }

    /// Call it after the control is enabled or disabled.
    func refresh() {
        let isEnabled = (control as? NSControl)?.isEnabled ?? true
        let next: HostFeedbackState = !isEnabled ? .rest : pressed ? .pressed : hovered ? .hovered : .rest
        guard next != state else { return }
        state = next
        paint(animated: window != nil)
        move(animated: window != nil)
        stateChanged?(next)
    }

    private func paint(animated: Bool) {
        guard let layer else { return }
        let color = style.color(state, dark: effectiveAppearance.isDark).cgColor
        let previous = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        withoutLayerActions {
            layer.backgroundColor = color
            guard animated else { return layer.removeAnimation(forKey: "backgroundColor") }
            let animation = CABasicAnimation(keyPath: "backgroundColor")
            animation.fromValue = previous
            animation.duration = state == .pressed ? HostPointerMotion.pressDuration : HostPointerMotion.hoverDuration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animation.fillMode = .backwards
            layer.add(animation, forKey: "backgroundColor")
        }
    }

    private func move(animated: Bool) {
        guard style.motion != .still, let layer = moving?.layer else { return }
        HostPointerMotion.apply(to: layer, hovered: state == .hovered, pressed: state == .pressed,
                                round: style.motion == .round, animated: animated)
    }

    /// The ring belongs to moving about with the keyboard: a click, or a window
    /// that puts the focus somewhere as it opens, leaves it out.
    private func focusMoved() {
        guard let control, let window else { return }
        let byKeyboard = window.firstResponder === control && NSApp?.currentEvent?.type == .keyDown
        let ring: NSFocusRingType = byKeyboard ? .exterior : .none
        guard control.focusRingType != ring else { return }
        control.focusRingType = ring
        control.noteFocusRingMaskChanged()
        control.needsDisplay = true
        if byKeyboard { (control.enclosingScrollView as? HostScrollView)?.reveal(control.bounds, of: control) }
    }
}

/// Artwork with a fill of its own, which the tint has to lie above and the
/// text below.
@MainActor
protocol HostFeedbackSurface: NSView {
    func place(_ feedback: HostPointerFeedback)
}

private var feedbackKey: UInt8 = 0

extension NSView {
    func addDragCursorRect(isDragging: Bool = false) {
        addCursorRect(bounds, cursor: isDragging ? .closedHand : .openHand)
    }

    var pointerFeedback: HostPointerFeedback? {
        objc_getAssociatedObject(self, &feedbackKey) as? HostPointerFeedback
    }

    /// Without `sibling` the tint lies below every subview, so a fill that is a
    /// subview has to be named or it hides the tint. Without `tracksPointer` the
    /// control sets `hovered` itself, since the tint covers only a part of it.
    @discardableResult
    func answerPointer(_ style: HostFeedbackStyle, in surface: NSView? = nil, above sibling: NSView? = nil,
                       moving: NSView? = nil, tracksPointer: Bool = true) -> HostPointerFeedback {
        pointerFeedback?.removeFromSuperview()
        wantsLayer = true
        let feedback = HostPointerFeedback(style, control: self, moving: moving ?? self, tracksPointer: tracksPointer)
        objc_setAssociatedObject(self, &feedbackKey, feedback, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        if let surface = surface as? HostFeedbackSurface {
            surface.place(feedback)
        } else {
            (surface ?? self).addSubview(feedback, positioned: sibling == nil ? .below : .above, relativeTo: sibling)
        }
        focusRingType = .none
        return feedback
    }

    func showKeyboardFocusOnly() {
        let feedback = HostPointerFeedback(.init(tint: .none, shape: .rounded(0), motion: .still), control: self,
                                           moving: self, tracksPointer: false)
        objc_setAssociatedObject(self, &feedbackKey, feedback, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        feedback.isHidden = true
        addSubview(feedback)
        focusRingType = .none
    }
}

/// A button that draws its own look. AppKit asks the cell for the ring only as
/// the cell draws, which these cells leave to the view.
class HostFeedbackButton: NSButton {
    override var focusRingMaskBounds: NSRect { pointerFeedback?.focusPath.bounds ?? bounds }
    override func drawFocusRingMask() { pointerFeedback?.focusPath.fill() }
}

/// Mouse tracking sets isHighlighted; performClick(_:) and highlight(_:) change
/// it only inside highlight(_:withFrame:in:).
class HostFeedbackCell: NSButtonCell {
    var highlightChanged: (() -> Void)?

    override var isHighlighted: Bool { didSet { if oldValue != isHighlighted { pressChanged() } } }
    override var isEnabled: Bool { didSet { if oldValue != isEnabled { controlView?.pointerFeedback?.refresh() } } }

    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
        let wasHighlighted = isHighlighted
        super.highlight(flag, withFrame: cellFrame, in: controlView)
        if wasHighlighted != isHighlighted { pressChanged() }
    }

    override func performClick(_ sender: Any?) {
        super.performClick(sender)
        pressChanged()
    }

    private func pressChanged() {
        controlView?.pointerFeedback?.pressed = isHighlighted
        highlightChanged?()
    }
}

extension HostStyle {
    static func link(_ color: NSColor, _ state: HostFeedbackState) -> NSColor {
        guard state != .rest else { return color }
        return NSColor(name: nil) { appearance in
            var mixed = color
            appearance.performAsCurrentDrawingAppearance {
                let ink = appearance.isDark ? NSColor.white : .black
                mixed = color.usingColorSpace(.sRGB)?.blended(withFraction: state == .pressed ? 0.45 : 0.25, of: ink) ?? color
            }
            return mixed
        }
    }
}
