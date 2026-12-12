import AppKit

/// The one-line Editor Mode hint over the stage.
final class StageHintChipView: HostView {
    var text: String {
        get { label.text }
        set {
            guard newValue != label.text else { return }
            label.text = newValue
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    private let glass = StageGlassView(cornerRadius: 12, veil: 0.52, blur: 16, saturation: 1.5)
    private let label = HostLabel(style: .init(size: 11.5, weight: .medium), color: HostStyle.Chrome.body)

    override init() {
        super.init()
        setAccessibilityElement(false)
        label.lineLimit = 1
        addSubview(glass)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func setStageSpace(_ space: NSView) { glass.setEditorStageSpace(space) }

    override var intrinsicContentSize: NSSize {
        let text = label.size(forWidth: .infinity)
        return NSSize(width: text.width + 24, height: text.height + 10)
    }

    override func layout() {
        super.layout()
        glass.frame = bounds
        let padding = HostStyle.Settings.Space.s3
        label.frame = NSRect(x: padding, y: 5, width: max(0, bounds.width - 2 * padding), height: max(0, bounds.height - 10))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
