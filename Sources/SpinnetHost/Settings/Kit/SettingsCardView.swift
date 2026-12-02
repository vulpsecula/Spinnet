import AppKit

/// SwiftUI's settingsCard(cornerRadius:): the content on stage glass (veil
/// 0.74, blur 30, saturation 1.7, the stage's softness), a 0.5-point inner
/// hairline of Chrome.line(0.06) (the label colour at 0.4 under Increase
/// Contrast) and a soft shadow (Chrome.shadow at 0.14, radius 16, 12 down).
/// The card is as large as its content.
final class SettingsCardView: HostView {
    /// Add the card's content here. Flipped, as every Host view is.
    let contentView: NSView = HostView()

    private let glass: StageGlassView
    private let border = CAShapeLayer()

    init(cornerRadius: CGFloat = 18) {
        glass = StageGlassView(cornerRadius: cornerRadius, veil: 0.74, blur: 30, saturation: 1.7)
        super.init()
        setAccessibilityElement(false)
        addSubview(glass)
        glass.layer?.addSublayer(border)
        border.fillColor = nil
        border.lineWidth = 0.5
        contentView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentView)
        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentView.topAnchor.constraint(equalTo: topAnchor),
            contentView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayOptionsChanged(_:)),
                                                          name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                          object: nil)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        glass.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        border.frame = glass.bounds
        let inset = glass.bounds.insetBy(dx: 0.25, dy: 0.25)
        border.path = StageGlassView.outline(in: inset, radius: glass.cornerRadius - 0.25)
        // The glass is opaque inside its outline. Casting the shadow from the
        // outline spares an offscreen pass on every frame of the flowing stage.
        glass.layer?.shadowPath = StageGlassView.outline(in: glass.bounds, radius: glass.cornerRadius)
        CATransaction.commit()
    }

    override func updateLayerColors() {
        border.strokeColor = (HostStyle.increaseContrast ? HostStyle.quietFill(0.4) : HostStyle.Chrome.line(0.06)).cgColor
        let shadow = NSShadow()
        shadow.shadowColor = HostStyle.faded(HostStyle.Chrome.shadow, 0.14)
        shadow.shadowBlurRadius = 16
        shadow.shadowOffset = NSSize(width: 0, height: -12)
        glass.shadow = shadow
    }

    @objc private func displayOptionsChanged(_ notification: Notification) { refreshLayerColors() }
}
