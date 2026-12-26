import AppKit

final class SettingsCardView: HostView {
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
