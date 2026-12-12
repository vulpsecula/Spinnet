import AppKit

/// A grouped Settings card (Liquid Glass Design Spec, "single-layer
/// cards"): one quiet fill, a 0.5-point outline (the increased-contrast
/// stroke when macOS asks for it), continuous corners of radius.md, no
/// glass and no shadow. Rows inside are separated by 0.5-point hairlines,
/// never by nested borders. The card is as large as its content.
final class SettingsCardView: HostView {
    /// Add the card's content here. Flipped, as every Host view is.
    let contentView: NSView = HostView()

    private let cornerRadius: CGFloat

    init(cornerRadius: CGFloat = HostStyle.Settings.Radius.md) {
        self.cornerRadius = cornerRadius
        super.init()
        setAccessibilityElement(false)
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = HostStyle.Settings.hairline
        contentView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentView)
        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentView.topAnchor.constraint(equalTo: topAnchor),
            contentView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        observeDisplayOptionsForColors()
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        withoutLayerActions {
            layer?.backgroundColor = HostStyle.Settings.cardFill.cgColor
            layer?.borderColor = HostStyle.Settings.cardLine.cgColor
        }
    }
}
