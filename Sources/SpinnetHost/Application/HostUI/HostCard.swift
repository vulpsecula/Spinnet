import AppKit

final class HostCard: HostView {
    let contentView = HostView()

    private let increaseContrast: () -> Bool

    init(padding: CGFloat = HostStyle.Space.l, increaseContrast: @escaping () -> Bool = { HostStyle.increaseContrast }) {
        self.increaseContrast = increaseContrast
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
        layer?.borderWidth = HostStyle.Settings.hairline
        observeDisplayOptionsForColors()
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.Settings.cardFill.cgColor
        layer?.borderColor = (increaseContrast() ? HostStyle.contrastLine : HostStyle.Settings.cardLine).cgColor
    }
}
