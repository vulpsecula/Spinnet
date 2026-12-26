import AppKit

final class SettingsCardRowView: HostView {
    let textView: SettingsRowTextView
    private let verticalPadding: CGFloat
    var control: NSView {
        didSet {
            guard oldValue !== control else { return }
            oldValue.removeFromSuperview()
            installControl()
        }
    }

    init(title: String, detail: String? = nil, control: NSView, verticalPadding: CGFloat = HostStyle.Settings.Space.s3) {
        self.verticalPadding = verticalPadding
        textView = SettingsRowTextView(title: title, detail: detail)
        self.control = control
        super.init()
        textView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textView)
        let hug = heightAnchor.constraint(equalToConstant: 0)
        hug.priority = NSLayoutConstraint.Priority(749)
        let floor = heightAnchor.constraint(greaterThanOrEqualToConstant: HostStyle.Settings.Control.lg)
        floor.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: leadingAnchor),
            textView.centerYAnchor.constraint(equalTo: centerYAnchor),
            hug, floor
        ] + verticalInsets(for: textView))
        installControl()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        // Auto Layout aligns each frame to the window's backing pixels.
        // Centre within the row's own snapped frame to keep half-point ties
        // consistent when the row is placed above or below a hairline.
        let scale = window?.backingScaleFactor ?? 1
        for view in [textView, control] {
            let centerY = ((bounds.midY - view.frame.height / 2) * scale).rounded() / scale
            if view.frame.minY != centerY {
                view.setFrameOrigin(NSPoint(x: view.frame.minX, y: centerY))
            }
        }
    }

    private func installControl() {
        control.translatesAutoresizingMaskIntoConstraints = false
        addSubview(control)
        let gap = control.leadingAnchor.constraint(equalTo: textView.trailingAnchor, constant: 16)
        gap.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([
            gap,
            control.trailingAnchor.constraint(equalTo: trailingAnchor),
            control.centerYAnchor.constraint(equalTo: centerYAnchor),
        ] + verticalInsets(for: control))
    }

    private func verticalInsets(for view: NSView) -> [NSLayoutConstraint] {
        let insets = [
            view.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: verticalPadding),
            view.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -verticalPadding)
        ]
        // Allow the padding to collapse while a newly mounted row is zero-sized.
        for inset in insets { inset.priority = NSLayoutConstraint.Priority(999) }
        return insets
    }
}
