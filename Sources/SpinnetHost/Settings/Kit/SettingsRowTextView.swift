import AppKit

/// A Settings row's text: the title (font.body, 13 pt medium, the label
/// colour) over an optional detail (font.bodySm, 12 pt, the secondary
/// label colour, line spacing 2.5, wrapping), 2 points apart, filling the
/// width at the leading edge.
final class SettingsRowTextView: HostView {
    var title: String { didSet { titleLabel.text = title } }
    var detail: String? { didSet { updateDetail() } }

    private let titleLabel: HostLabel
    private let detailLabel = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private lazy var titleBottom = titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor)
    private var detailConstraints: [NSLayoutConstraint] = []

    init(title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
        titleLabel = HostLabel(title, style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.label)
        super.init()
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        // Prefer the natural width of either line when no width is imposed.
        // Both labels still wrap at the width the row gives them.
        for label in [titleLabel, detailLabel] {
            label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(251), for: .horizontal)
        }
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.lineSpacing = 2.5
        addSubview(titleLabel)
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        let gap = detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: HostStyle.Settings.subtitleGap)
        // The row starts at zero height before its first fitting-size query.
        gap.priority = NSLayoutConstraint.Priority(999)
        detailConstraints = [
            gap,
            detailLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            detailLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            detailLabel.bottomAnchor.constraint(equalTo: bottomAnchor)
        ]
        updateDetail()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func updateDetail() {
        if let detail {
            titleBottom.isActive = false
            detailLabel.text = detail
            if detailLabel.superview == nil { addSubview(detailLabel) }
            NSLayoutConstraint.activate(detailConstraints)
        } else {
            NSLayoutConstraint.deactivate(detailConstraints)
            detailLabel.removeFromSuperview()
            titleBottom.isActive = true
        }
    }
}
