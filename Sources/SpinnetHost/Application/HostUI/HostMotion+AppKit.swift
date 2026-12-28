import AppKit
import QuartzCore

extension HostMotion {
    /// Fills backwards: the first frame can be drawn for a time before the
    /// animation begins, and would otherwise show the value it ends at.
    func animation(keyPath: String) -> CAAnimation {
        if HostStyle.reduceMotion {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.duration = 0.12
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.fillMode = .backwards
            return animation
        }

        let animation = CASpringAnimation(keyPath: keyPath)
        animation.mass = 1
        (animation.stiffness, animation.damping) = caSpring
        animation.duration = animation.settlingDuration
        animation.fillMode = .backwards
        return animation
    }

    /// NSAnimationContext has no springs, so this runs an ease-out curve fitted
    /// to the spring's path. Animate a layer property with animation(keyPath:)
    /// for the exact spring.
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

    var nearlySettledDuration: Double {
        let omega = 2 * Double.pi / response
        guard dampingFraction < 1 else {
            return 7.43 / omega
        }
        let zeta = dampingFraction
        return log(200 / (1 - zeta * zeta).squareRoot()) / (zeta * omega)
    }
}

extension CALayer {
    /// Reduce Motion's stand-in for a part that slides: what this layer shows
    /// fades into what it shows after the current changes.
    func crossFade() {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.12
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        add(fade, forKey: kCATransition)
    }
}

extension CATransform3D {
    /// AppKit anchors a layer-backed view's layer at its origin, so a plain
    /// scale would shrink it towards a corner.
    static func scale(_ factor: CGFloat, about centre: CGPoint) -> CATransform3D {
        let scaled = CATransform3DScale(CATransform3DMakeTranslation(centre.x, centre.y, 0), factor, factor, 1)
        return CATransform3DTranslate(scaled, -centre.x, -centre.y, 0)
    }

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

    /// The centre is baked into the keyframes, so only HostTurningView may call
    /// this: it rebuilds the turn whenever the view's geometry changes.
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

/// The centre and sense come from the view, not its layer: AppKit brings a
/// backing layer's bounds and flip up to date only on a later pass. A turn
/// asked for before the view is laid out in a window waits until it is.
class HostTurningView: NSView {
    private struct Turn {
        var from: CGFloat
        var to: CGFloat
        /// Set for a spin: the sign of `to` follows the layer tree's flip.
        var clockwise: Bool?
        var duration: CFTimeInterval
        var timing: CAMediaTimingFunction?
        var repeats: Bool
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

    func spin(clockwise: Bool = true, period: CFTimeInterval, forKey key: String) {
        guard turns[key]?.repeats != true else { return }
        turns[key] = Turn(from: 0, to: 2 * .pi, clockwise: clockwise, duration: period, timing: nil, repeats: true)
        rebuildTurns(force: true)
    }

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

enum HostPointerMotion {
    static let hoverDuration: CFTimeInterval = 0.14
    static let pressDuration: CFTimeInterval = 0.09

    static func scale(hovered: Bool, pressed: Bool, round: Bool) -> CGFloat {
        guard !HostStyle.reduceMotion else { return 1 }
        if pressed { return round ? 0.96 : 0.985 }
        if hovered { return round ? 1.04 : 1.01 }
        return 1
    }

    static func apply(to layer: CALayer, hovered: Bool, pressed: Bool, round: Bool, animated: Bool) {
        let target = CATransform3D.scale(scale(hovered: hovered, pressed: pressed, round: round),
                                         about: layer.turningCentre)
        let from = (layer.presentation() ?? layer).transform
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = target
        if animated {
            let animation = CABasicAnimation(keyPath: "transform")
            animation.fromValue = NSValue(caTransform3D: from)
            animation.duration = pressed ? pressDuration : hoverDuration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animation.fillMode = .backwards
            layer.add(animation, forKey: "transform")
        } else {
            layer.removeAnimation(forKey: "transform")
        }
        CATransaction.commit()
    }
}
