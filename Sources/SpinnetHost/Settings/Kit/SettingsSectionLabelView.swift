import AppKit

/// A page section's heading above its card: font.body semibold in the
/// label colour, 4 points in from the leading edge, read by VoiceOver as a
/// heading.
final class SettingsSectionLabelView: HostView {
    var title: String { didSet { label.text = title } }

    private let label: HostLabel

    init(title: String) {
        self.title = title
        label = .panelSectionLabel(title, color: HostStyle.Chrome.label)
        super.init()
        label.accessibilityKind = .heading
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        let inset = label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4)
        // The wrapper starts at zero width before its first fitting-size query.
        inset.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([
            inset,
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}
