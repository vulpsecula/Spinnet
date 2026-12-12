import AppKit

/// A floating Settings surface in system Liquid Glass, as the Liquid Glass
/// Design Spec's four states ask:
/// - macOS 26 and later: `NSGlassEffectView` in the given style, cut to a
///   continuous rounded rectangle; a 0.5-point stroke only under Increase
///   Contrast.
/// - Earlier macOS: the popover material with a 0.5-point outline.
/// - Reduce Transparency: a solid window-coloured fill with an outline.
/// - Reduce Motion is the caller's: this view never animates.
/// Put content in `contentView`, never another glass view (no glass on glass).
final class SettingsGlassView: HostView {
    enum Style { case regular, clear }

    let contentView: NSView = HostView()
    var cornerRadius: CGFloat { didSet { if cornerRadius != oldValue { rebuild() } } }

    private let style: Style
    private var effect: NSView?
    private let outline = CAShapeLayer()

    init(style: Style = .regular, cornerRadius: CGFloat) {
        self.style = style
        self.cornerRadius = cornerRadius
        super.init()
        setAccessibilityElement(false)
        outline.fillColor = nil
        outline.lineWidth = HostStyle.Settings.hairline
        outline.zPosition = 1
        layer?.addSublayer(outline)
        observeDisplayOptionsForColors()
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        effect?.frame = bounds
        withoutLayerActions {
            outline.frame = bounds
            outline.path = StageGlassView.outline(in: bounds.insetBy(dx: 0.25, dy: 0.25), radius: max(0, cornerRadius - 0.25))
        }
    }

    override func updateLayerColors() { rebuild() }

    private var builtState: (transparent: Bool, contrast: Bool, radius: CGFloat)?

    private func rebuild() {
        let transparent = !HostStyle.reduceTransparency
        let contrast = HostStyle.increaseContrast
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        if builtState?.transparent != transparent || builtState?.radius != cornerRadius || effect == nil && transparent {
            effect?.removeFromSuperview()
            effect = nil
            contentView.removeFromSuperview()
            if transparent {
                let view = makeEffect()
                view.frame = bounds
                addSubview(view)
                effect = view
                if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView {
                    contentView.translatesAutoresizingMaskIntoConstraints = true
                    contentView.autoresizingMask = [.width, .height]
                    contentView.frame = glass.bounds
                    glass.contentView = contentView
                } else {
                    view.addSubview(contentView)
                    pinContent(to: view)
                }
            } else {
                addSubview(contentView)
                pinContent(to: self)
            }
            builtState = (transparent, contrast, cornerRadius)
        }
        let nativeGlass: Bool = if #available(macOS 26.0, *) { effect is NSGlassEffectView } else { false }
        withoutLayerActions {
            layer?.backgroundColor = transparent ? nil : NSColor.windowBackgroundColor.cgColor
            layer?.masksToBounds = !transparent || !nativeGlass
            let showsOutline = !transparent || !nativeGlass || contrast
            outline.isHidden = !showsOutline
            outline.strokeColor = (contrast ? HostStyle.Settings.cardLine
                : transparent ? HostStyle.Chrome.line(0.14) : HostStyle.Settings.cardLine).cgColor
        }
        needsLayout = true
    }

    private func makeEffect() -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = style == .clear ? .clear : .regular
            glass.cornerRadius = cornerRadius
            return glass
        }
        let material = NSVisualEffectView()
        material.material = .popover
        material.blendingMode = .withinWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = cornerRadius
        material.layer?.cornerCurve = .continuous
        material.layer?.masksToBounds = true
        return material
    }

    private func pinContent(to container: NSView) {
        contentView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: container.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}
