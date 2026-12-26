import AppKit
import SpinnetCore

final class PageTitledFieldView: PageLayoutView {
    let title = HostLabel(style: HostTextStyle(size: 12, weight: .semibold), color: PluginUIStyle.fieldLabel)
    let field: NSView

    init(field: NSView) {
        self.field = field
        super.init()
        title.accessibilityKind = .hidden
        addSubview(title)
        addSubview(field)
        setAccessibilityChildren([field])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(title text: String?) {
        title.text = text ?? ""
        title.isHidden = text?.isEmpty ?? true
        invalidatePageLayout()
    }

    private var titleHeight: CGFloat {
        title.isHidden ? 0 : title.size(forWidth: .infinity).height + PluginUIStyle.fieldLabelGap
    }

    private func fieldHeight(width: CGFloat) -> CGFloat {
        if let layout = field as? PageLayoutView { return layout.size(forWidth: width).height }
        let natural = field.intrinsicContentSize
        guard let control = field as? NSControl else { return natural.height }
        return control.alignmentRect(forFrame: NSRect(origin: .zero, size: natural)).height
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        NSSize(width: width, height: titleHeight + fieldHeight(width: width))
    }

    override func controlCentre(forWidth width: CGFloat) -> CGFloat {
        titleHeight + fieldHeight(width: width) / 2
    }

    override func layout() {
        super.layout()
        let top = titleHeight
        if !title.isHidden {
            let size = title.size(forWidth: bounds.width)
            place(title, y: 0, size: NSSize(width: min(size.width, bounds.width), height: size.height))
        }
        let height = fieldHeight(width: bounds.width)
        if let control = field as? NSControl, !(field is NSTextField) {
            let rect = NSRect(x: 0, y: pixelRounded(top), width: bounds.width, height: height)
            control.frame = control.frame(forAlignmentRect: rect)
        } else {
            place(field, y: top, size: NSSize(width: bounds.width, height: height))
        }
    }
}
