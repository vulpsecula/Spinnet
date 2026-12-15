import AppKit

class PluginLibraryToolButton: PluginLibraryButton {
    private let glyph: PluginLibraryGlyphView
    private let capsule: PluginLibraryCapsule
    private var tracking: NSTrackingArea?
    private var hovering = false
    private let tracksHover: Bool
    var spins = false { didSet { refresh() } }
    private let quiet: Bool

    init(icon: PhosphorIcon, label: String, size: CGFloat = 32, tracksHover: Bool = true, quiet: Bool = false, action: @escaping () -> Void = {}) {
        self.tracksHover = tracksHover
        self.quiet = quiet
        glyph = PluginLibraryGlyphView(icon, size: size == 26 ? 15 : size * 0.5, color: HostStyle.Chrome.body)
        capsule = PluginLibraryCapsule([glyph], padding: 0, height: size, width: size)
        super.init(title: label, content: capsule, action: action)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override var isEnabled: Bool { didSet { refresh() } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracksHover else { return }
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; refresh() }
    override func mouseExited(with event: NSEvent) { hovering = false; refresh() }

    private func refresh() {
        capsule.fill = { [quiet, hovering] in
            quiet ? (HostStyle.Chrome.well(hovering ? 0.08 : 0), nil) : HostStyle.Settings.buttonGlass
        }
        capsule.border = { [quiet] in quiet ? .clear : HostStyle.Chrome.line(0.06) }
        capsule.shadowTint = { [quiet, hovering, enabled = isEnabled] in
            quiet ? .clear : HostStyle.faded(HostStyle.Chrome.shadow, hovering && enabled ? 0.16 : 0.08)
        }
        capsule.alphaValue = isEnabled || spins ? 1 : 0.45
        glyph.color = spins ? .controlAccentColor : quiet ? HostStyle.Chrome.secondary : HostStyle.Chrome.body
        glyph.wantsLayer = spins && !HostStyle.reduceMotion
        if spins && !HostStyle.reduceMotion {
            if glyph.layer?.animation(forKey: "spin") == nil {
                let animation = CABasicAnimation(keyPath: "transform.rotation.z")
                animation.toValue = -2 * Double.pi
                animation.duration = 1
                animation.repeatCount = .infinity
                glyph.layer?.add(animation, forKey: "spin")
            }
        } else {
            glyph.layer?.removeAnimation(forKey: "spin")
        }
        capsule.refreshLayerColors()
    }
}
