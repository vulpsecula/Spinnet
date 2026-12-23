import AppKit

/// A row with a title and its recorder or segments at the trailing edge.
final class OpenMenuTriggerRowView: OpenMenuRowContent {
    private let title: HostLabel
    private let control: NSView
    private let controlWidth: CGFloat?

    init(title: String, control: NSView, controlWidth: CGFloat? = nil) {
        self.title = Self.title(title)
        self.control = control
        self.controlWidth = controlWidth
        super.init()
        addSubview(self.title)
        addSubview(control)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var controlSize: NSSize {
        let size = control.intrinsicContentSize
        // A switcher grows past its usual width rather than crowd its titles.
        let width = control is CapsuleSegmentedControl ? max(controlWidth ?? 0, size.width) : controlWidth ?? size.width
        return NSSize(width: width, height: size.height)
    }

    override func height(at width: CGFloat) -> CGFloat {
        max(title.size(forWidth: width - controlSize.width - 20).height, controlSize.height)
    }

    override func layout() {
        super.layout()
        let controlSize = controlSize
        let titleSize = title.size(forWidth: bounds.width - controlSize.width - 20)
        place(title, x: 0, y: (bounds.height - titleSize.height) / 2, size: titleSize)
        place(control, x: bounds.width - controlSize.width, y: (bounds.height - controlSize.height) / 2, size: controlSize)
    }
}
