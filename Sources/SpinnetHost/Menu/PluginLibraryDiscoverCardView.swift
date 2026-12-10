import AppKit

final class PluginLibraryDiscoverCardView: PluginLibraryLayout {
    private let line: PluginLibraryLine
    private let artwork = CAGradientLayer()
    private let detail: HostLabel

    init(browse: @escaping () -> Void) {
        let title = PluginLibraryLine([
            PluginLibraryGlyphView(.sparkle, size: 19, color: .controlAccentColor),
            HostLabel.library(localized("Discover More Plugins"), size: 15.5, weight: .bold)
        ], spacing: 8)
        detail = HostLabel.library(localized("Extend Spinnet with community Plugins."), size: 12,
                                       color: HostStyle.Chrome.secondary)
        let words = detail.text.split(separator: " ", omittingEmptySubsequences: false)
        if words.count > 2 {
            let balanced = words.dropLast(2).joined(separator: " ") + " " + words.suffix(2).joined(separator: "\u{00A0}")
            detail.attributedText = NSAttributedString(string: balanced)
            detail.setAccessibilityValue(detail.text)
        }
        let text = localized("Browse Marketplace")
        let capsule = PluginLibraryCapsule([
            HostLabel.library(text, size: 12.5, weight: .semibold, color: .controlAccentColor, lines: 1),
            PluginLibraryGlyphView(.arrowRight, size: 12, color: .controlAccentColor)
        ], padding: 14, height: 28)
        capsule.border = { .clear }
        capsule.shadowTint = { HostStyle.faded(HostStyle.Chrome.shadow, 0.10) }
        capsule.radius = 3
        let button = PluginLibraryButton(title: text, content: capsule, action: browse)
        let copy = PluginLibraryStack()
        copy.items = [.init(title, after: 4), .init(detail, after: 10), .init(button)]
        line = PluginLibraryLine([copy, PuzzleTilesView()], spacing: 8, flexible: 0)
        line.insets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 12)
        super.init()
        layer?.addSublayer(artwork)
        artwork.cornerCurve = .continuous
        artwork.cornerRadius = 16
        artwork.borderWidth = 0.5
        artwork.startPoint = CGPoint(x: 0, y: 0)
        artwork.endPoint = CGPoint(x: 1, y: 1)
        addSubview(line)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { line.measure(width: width) }

    override func placeContent() {
        withoutLayerActions { artwork.frame = bounds }
        line.frame = bounds
        detail.setAccessibilityValue(detail.text)
    }

    override func updateLayerColors() {
        let accent = NSColor.controlAccentColor
        artwork.colors = [accent.withAlphaComponent(0.10).cgColor, accent.withAlphaComponent(0.05).cgColor]
        artwork.borderColor = accent.withAlphaComponent(0.10).cgColor
    }
}
