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
}
