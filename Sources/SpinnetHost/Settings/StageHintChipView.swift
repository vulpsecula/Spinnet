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

    var isAppearancePreview = false {
        didSet {
            guard oldValue != isAppearancePreview else { return }
            glass.cornerRadius = isAppearancePreview ? HostStyle.Settings.Radius.sm : HostStyle.Settings.Radius.md
            glass.veil = isAppearancePreview ? HostStyle.Settings.stageControlVeil : 0.52
            label.style = isAppearancePreview ? HostStyle.Settings.Font.caption : HostStyle.Settings.Font.footer
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    private let glass = StageGlassView(cornerRadius: HostStyle.Settings.Radius.md, veil: 0.52, blur: 16, saturation: 1.5)
    private let label = HostLabel(style: HostStyle.Settings.Font.footer, color: HostStyle.Chrome.body)

    override init() {
        super.init()
        setAccessibilityElement(false)
        label.lineLimit = 1
        addSubview(glass)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    static let verticalPadding = HostStyle.Settings.Space.s1

    func setStageSpace(_ space: NSView) { glass.setEditorStageSpace(space) }

    override var intrinsicContentSize: NSSize {
        let text = label.size(forWidth: .infinity)
        // The hint capsule: padding 4 12 (the Menu board, option C).
        return NSSize(width: text.width + 2 * HostStyle.Settings.Space.s3,
                      height: isAppearancePreview ? HostStyle.Settings.Control.sm : text.height + 2 * Self.verticalPadding)
    }

    override func layout() {
        super.layout()
        glass.frame = bounds
        let padding = HostStyle.Settings.Space.s3
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(x: padding, y: (bounds.height - height) / 2, width: max(0, bounds.width - 2 * padding), height: height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
