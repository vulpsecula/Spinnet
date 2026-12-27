import Foundation

/// One moment of the sidebar foot card turning from off to Open Menu. The card
/// at rest is a moment too: `start` while Spinnet is off, `end` while it is on.
struct SettingsTurnOnMoment: Equatable {
    static let duration: TimeInterval = 1.35
    static let start = SettingsTurnOnMoment(time: 0)
    static let end = SettingsTurnOnMoment(time: duration)

    let time: TimeInterval

    /// The accent spreading from the button over the card, 0 to 1.
    var flood: Double { easeOut(part(0.06, 0.4)) }
    /// Open Menu opening from the mark, 0 to 1.
    var reveal: Double { easeOut(part(0.55, 0.92)) }
    var showsOpenMenu: Bool { time >= 0.42 }

    /// Starts from the size the press left the card at.
    func cardScale(from start: Double) -> Double {
        guard time < Self.duration else { return 1 }
        let pressed = 0.08
        guard time > pressed else { return start + (0.97 - start) * time / pressed }
        let since = time - pressed
        return 1 - 0.03 * exp(-since / 0.05) + 0.06 * exp(-since / 0.16) * sin(since / 0.09)
    }

    var markScale: Double { 1 + 0.3 * swell(0.1, 0.75) }
    /// The mark's colour goes from off to white, then to on.
    var markWhite: Double { part(0.08, 0.2) }
    var markOn: Double { part(0.55, 0.7) }

    var dotOn: Double { part(0.74, 0.84) }
    var dotScale: Double { 1 + 0.6 * swell(0.74, 1) }
    var dotPulse: Double { part(0.78, 1.2) }

    /// The two rings leaving the card, and the dots leaving the mark.
    var rings: [Double] { [part(0.28, 0.88), part(0.46, 1.06)] }
    var burst: Double { part(0.5, 0.95) }

    var titleRise: Double { easeOut(part(0.58, 0.85)) }
    func glyphScale(_ index: Int) -> Double {
        guard !isAtRest else { return 1 }
        let since = time - 0.68 - 0.09 * Double(index)
        return since <= 0 ? 0 : max(0, 1 - exp(-since / 0.09) * cos(since / 0.07))
    }

    private var isAtRest: Bool { time <= 0 || time >= Self.duration }

    private func part(_ from: Double, _ to: Double) -> Double { min(max((time - from) / (to - from), 0), 1) }
    private func swell(_ from: Double, _ to: Double) -> Double { sin(.pi * part(from, to)) }
}

func easeOut(_ progress: Double) -> Double { 1 - pow(1 - progress, 3) }
