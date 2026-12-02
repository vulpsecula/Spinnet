import AppKit

/// Content inset by padding, leading-aligned in a full-width card with
/// a continuous corner and a one-point inner hairline.
final class HostCard: HostView {
    /// Add and constrain the card's content here.
    let contentView = NSView()

    init(padding: CGFloat = HostStyle.Space.l) {
        super.init()
        contentView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentView)
        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
            contentView.topAnchor.constraint(equalTo: topAnchor, constant: padding),
            contentView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding)
        ])
        setAccessibilityElement(false)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        layer?.cornerRadius = HostStyle.Radius.card
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.7).cgColor
        layer?.borderColor = HostStyle.quietFill(HostStyle.increaseContrast ? 0.4 : 0.06).cgColor
    }
}
