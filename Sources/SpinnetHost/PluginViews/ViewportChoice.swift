import Foundation
import SpinnetCore

struct ViewportChoice {
    let profile: PluginPageDensityProfile
    let columns: Int
    let spacing: Double

    init(adaptive: PluginPageAdaptive, fit: PluginPageViewportFit, size: CGSize) {
        // Every profile is bounded and nonempty by the public parser. Declared
        // minima choose the most detailed profile; real text measurements below
        // may still require readable overflow when a declaration understates it.
        func columns(_ profile: PluginPageDensityProfile) -> Int {
            let gap = profile.spacing ?? adaptive.spacing
            let count = ((max(0, size.width) + gap) / (profile.minimumCardWidth + gap)).rounded(.down)
            return max(1, Int(min(Double(min(adaptive.maximumColumns, adaptive.content.count)), max(1, count))))
        }
        let profile = fit.profiles.reversed().first { profile in
            let count = columns(profile)
            let rows = (adaptive.content.count + count - 1) / count
            let gap = profile.spacing ?? adaptive.spacing
            return size.width >= profile.minimumCardWidth
                && Double(rows) * profile.minimumCardHeight + Double(rows - 1) * gap <= size.height
        } ?? fit.profiles[0]
        self.profile = profile
        self.columns = columns(profile)
        self.spacing = profile.spacing ?? adaptive.spacing
    }
}
