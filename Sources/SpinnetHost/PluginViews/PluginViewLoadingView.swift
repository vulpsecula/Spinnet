import AppKit

final class PluginViewLoadingView: PageLayoutView {
    private let spinner = NSProgressIndicator()
    private let label = HostLabel(localized("Loading…"), style: HostTextStyle(size: 10), color: .secondaryLabelColor)

    init(label accessibilityLabel: String) {
        super.init()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.startAnimation(nil)
        spinner.setAccessibilityElement(false)
        self.label.accessibilityKind = .hidden
        addSubview(spinner)
        addSubview(self.label)
        setAccessibilityElement(true)
        setAccessibilityRole(.unknown)
        setAccessibilityChildren([])
        setAccessibilityLabel(accessibilityLabel)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(label accessibilityLabel: String) {
        setAccessibilityLabel(accessibilityLabel)
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let spinnerSize = spinner.intrinsicContentSize
        let textSize = label.size(forWidth: max(1, width - spinnerSize.width - 6))
        return NSSize(width: spinnerSize.width + 6 + textSize.width,
                      height: max(spinnerSize.height, textSize.height))
    }

    override func layout() {
        super.layout()
        let spinnerSize = spinner.intrinsicContentSize
        let textSize = label.size(forWidth: max(1, bounds.width - spinnerSize.width - 6))
        place(spinner, x: 0, y: (bounds.height - spinnerSize.height) / 2, size: spinnerSize)
        place(label, x: spinnerSize.width + 6, y: (bounds.height - textSize.height) / 2, size: textSize)
    }
}
