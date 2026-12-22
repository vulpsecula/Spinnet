import AppKit
import QuartzCore

extension HostMotion {
    /// A CASpringAnimation for keyPath with this motion's response and
    /// damping (unit mass, `caSpring`), lasting its settlingDuration; under
    /// HostStyle.reduceMotion a 0.12 s ease-in-out CABasicAnimation.
    func animation(keyPath: String) -> CAAnimation {
        if HostStyle.reduceMotion {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.duration = 0.12
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            return animation
        }

        let animation = CASpringAnimation(keyPath: keyPath)
        animation.mass = 1
        (animation.stiffness, animation.damping) = caSpring
        animation.duration = animation.settlingDuration
        return animation
    }

    /// Runs changes made through animator proxies inside an
    /// NSAnimationContext timed like this spring (or 0.12 s under Reduce
    /// Motion), with allowsImplicitAnimation on. NSAnimationContext has no
    /// springs, so this runs for nearlySettledDuration on an ease-out curve
    /// fitted to a critically damped spring's path; layer properties
    /// animated with animation(keyPath:) get the exact spring.
    func animate(_ changes: () -> Void, completion: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            if HostStyle.reduceMotion {
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            } else {
                context.duration = nearlySettledDuration
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.35, 0.25, 1)
            }
            context.allowsImplicitAnimation = true
            changes()
        } completionHandler: {
            completion?()
        }
    }

    /// How long this spring takes, from rest, to come within 0.5% of its
    /// target and stay there: what the eye sees as its whole motion.
    var nearlySettledDuration: Double {
        let omega = 2 * Double.pi / response
        guard dampingFraction < 1 else {
            // Critically damped: 1 − e^(−ωt)(1 + ωt) reaches 0.995 at ωt ≈ 7.43.
            return 7.43 / omega
        }
        // Under-damped: the envelope e^(−ζωt) / √(1 − ζ²) falls to 0.005.
        let zeta = dampingFraction
        return log(200 / (1 - zeta * zeta).squareRoot()) / (zeta * omega)
    }
}

extension CATransform3D {
    /// SwiftUI's scaleEffect, which scales about the view's centre. AppKit
    /// anchors a layer-backed view's layer at its origin, so a plain scale
    /// would shrink it towards a corner.
    static func scale(_ factor: CGFloat, about centre: CGPoint) -> CATransform3D {
        let scaled = CATransform3DScale(CATransform3DMakeTranslation(centre.x, centre.y, 0), factor, factor, 1)
        return CATransform3DTranslate(scaled, -centre.x, -centre.y, 0)
    }

    /// A turn of `angle` radians about `centre`, for the same reason.
    static func rotation(_ angle: CGFloat, about centre: CGPoint) -> CATransform3D {
        let turned = CATransform3DRotate(CATransform3DMakeTranslation(centre.x, centre.y, 0), angle, 0, 0, 1)
        return CATransform3DTranslate(turned, -centre.x, -centre.y, 0)
    }
}

extension CALayer {
    /// The layer's centre in the space its transform works in: AppKit
    /// anchors a layer-backed view's layer at its origin, where a plain
    /// `transform.rotation.z` swings the view around a corner.
    var turningCentre: CGPoint {
        CGPoint(x: bounds.width * (0.5 - anchorPoint.x), y: bounds.height * (0.5 - anchorPoint.y))
    }

    /// Turns the layer about `centre` from one angle to another (radians,
    /// in the layer's own sense). The centre is baked into the keyframes, so
    /// only HostTurningView calls this, and rebuilds the turn whenever the
    /// view's geometry changes.
    fileprivate func addTurn(from: CGFloat, to: CGFloat, about centre: CGPoint, duration: CFTimeInterval,
                             timing: CAMediaTimingFunction?, repeats: Bool, beginTime: CFTimeInterval,
                             forKey key: String) {
        // Keyframes an eighth of a half turn apart keep the centre still
        // while Core Animation interpolates between them.
        let steps = max(1, Int((abs(to - from) / (.pi / 8)).rounded(.up)))
        let animation = CAKeyframeAnimation(keyPath: "transform")
        animation.values = (0...steps).map { step in
            NSValue(caTransform3D: .rotation(from + (to - from) * CGFloat(step) / CGFloat(steps), about: centre))
        }
        animation.calculationMode = .linear
        animation.duration = duration
        animation.timingFunction = timing
        animation.beginTime = convertTime(beginTime, from: nil)
        animation.isRemovedOnCompletion = true
        if repeats { animation.repeatCount = .infinity }
        add(animation, forKey: key)
    }
}

/// A view that turns about its own centre: the Library and Marketplace
/// refresh spin, the toast spinner, disclosure carets. A turn is keyframes
/// about the view's centre and in its on-screen sense, so the view rebuilds
/// each running turn whenever its size, anchor or place in a window
/// changes, keeping the turn's phase. Both come from the view, not its
/// layer: AppKit brings a backing layer's bounds and flip up to date only
/// on a later pass. A turn asked for before the view is laid out in a
/// window (the first Marketplace spin starts while the Marketplace is being
/// built) waits until it is.
class HostTurningView: NSView {
    private struct Turn {
        var from: CGFloat
        var to: CGFloat
        /// Set for a spin: the sign of `to` follows the layer tree's flip.
        var clockwise: Bool?
        var duration: CFTimeInterval
        var timing: CAMediaTimingFunction?
        var repeats: Bool
        /// When the turn first ran, in media time; nil until then.
        var start: CFTimeInterval?
    }

    private struct Geometry: Equatable {
        var size: CGSize
        var anchor: CGPoint
        /// The superview's y points down, so a positive angle is clockwise.
        var flipped: Bool

        var centre: CGPoint {
            CGPoint(x: size.width * (0.5 - anchor.x), y: size.height * (0.5 - anchor.y))
        }
    }

    private var turns: [String: Turn] = [:]
    private var built: Geometry?

    /// Spins the view about its centre until `stopTurning(forKey:)`.
    func spin(clockwise: Bool = true, period: CFTimeInterval, forKey key: String) {
        guard turns[key]?.repeats != true else { return }
        turns[key] = Turn(from: 0, to: 2 * .pi, clockwise: clockwise, duration: period, timing: nil, repeats: true)
        rebuildTurns(force: true)
    }

    /// Turns the view about its centre from one angle to another (radians,
    /// in the layer's own sense), once.
    func turn(from: CGFloat, to: CGFloat, duration: CFTimeInterval, timing: CAMediaTimingFunction? = nil,
              forKey key: String) {
        turns[key] = Turn(from: from, to: to, clockwise: nil, duration: duration, timing: timing, repeats: false)
        rebuildTurns(force: true)
    }

    func stopTurning(forKey key: String) {
        turns[key] = nil
        layer?.removeAnimation(forKey: key)
    }

    func isTurning(forKey key: String) -> Bool { turns[key] != nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        rebuildTurns()
    }

    override func layout() {
        super.layout()
        rebuildTurns()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebuildTurns(force: true)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        rebuildTurns(force: true)
    }

    private func rebuildTurns(force: Bool = false) {
        guard !turns.isEmpty else { return }
        wantsLayer = true
        guard let layer else { return }
        let now = CACurrentMediaTime()
        turns = turns.filter { _, turn in turn.repeats || (turn.start.map { now < $0 + turn.duration } ?? true) }
        guard window != nil, let superview, bounds.width > 0, bounds.height > 0 else {
            // Not laid out in a window yet: any keyframes would bake the
            // wrong centre or sense. Wait for the geometry.
            for key in turns.keys { layer.removeAnimation(forKey: key) }
            built = nil
            return
        }
        let geometry = Geometry(size: bounds.size, anchor: layer.anchorPoint, flipped: superview.isFlipped)
        guard force || geometry != built else { return }
        built = geometry
        for (key, var turn) in turns {
            let start = turn.start ?? now
            turn.start = start
            turns[key] = turn
            var to = turn.to
            if let clockwise = turn.clockwise { to = clockwise == geometry.flipped ? abs(to) : -abs(to) }
            layer.addTurn(from: turn.from, to: to, about: geometry.centre, duration: turn.duration, timing: turn.timing,
                          repeats: turn.repeats, beginTime: start, forKey: key)
        }
    }
}

/// How a glass control answers the pointer, after the Glass layers board:
/// hover grows it to 1.01 over 0.14 s and a press shrinks it to 0.985 over
/// 0.09 s; a round icon button goes further, 1.04 and 0.96. Reduce Motion
/// holds every scale at 1.
enum HostPointerMotion {
    static let hoverDuration: CFTimeInterval = 0.14
    static let pressDuration: CFTimeInterval = 0.09

    static func scale(hovered: Bool, pressed: Bool, round: Bool) -> CGFloat {
        guard !HostStyle.reduceMotion else { return 1 }
        if pressed { return round ? 0.96 : 0.985 }
        if hovered { return round ? 1.04 : 1.01 }
        return 1
    }

    /// Scales `layer` about its centre to the state's scale, animated over
    /// the press or hover time when `animated`.
    static func apply(to layer: CALayer, hovered: Bool, pressed: Bool, round: Bool, animated: Bool) {
        let target = CATransform3D.scale(scale(hovered: hovered, pressed: pressed, round: round),
                                         about: CGPoint(x: layer.bounds.midX, y: layer.bounds.midY))
        let from = (layer.presentation() ?? layer).transform
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = target
        if animated {
            let animation = CABasicAnimation(keyPath: "transform")
            animation.fromValue = NSValue(caTransform3D: from)
            animation.duration = pressed ? pressDuration : hoverDuration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(animation, forKey: "transform")
        } else {
            layer.removeAnimation(forKey: "transform")
        }
        CATransaction.commit()
    }
}
