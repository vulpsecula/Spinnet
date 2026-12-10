import AppKit
import SpinnetCore

final class PageFieldBoxComponentView: PageLayoutView {
    private let box = PluginFieldBoxView()
    private let status = HostLabel(style: HostTextStyle(size: 10, weight: .medium), color: .secondaryLabelColor)
    private let field: NSView
    private let coordinator: NSObject
    private let multiline: Bool

    init(field: NSView, coordinator: NSObject, multiline: Bool) {
        self.field = field
        self.coordinator = coordinator
        self.multiline = multiline
        super.init()
        status.lineLimit = 1
        status.truncationMode = .middle
        status.accessibilityKind = .hidden
        for view in [box, field, status] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(status: String?, accent: PluginViewAccent?, focused: Bool) {
        self.status.text = status ?? ""
        self.status.textColor = accent?.nsColor ?? .secondaryLabelColor
        self.status.isHidden = status == nil
        box.accent = accent
        box.focused = focused
        invalidatePageLayout()
    }

    private func fieldHeight(width: CGFloat) -> CGFloat {
        guard multiline, let scroll = field as? NSScrollView, let text = scroll.documentView as? NSTextView else {
            return field.intrinsicContentSize.height
        }
        return max(PageMultilineTextField.minimumHeight,
                   FocusMovingTextEditor.idealHeight(of: text.string, width: width, maximum: PageMultilineTextField.maximumHeight))
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let width = max(140, width)
        let inner = width - 20
        let statusHeight = status.isHidden ? 0 : 3 + status.size(forWidth: inner).height
        return .init(width: width, height: 14 + fieldHeight(width: inner) + statusHeight)
    }

    override func layout() {
        super.layout()
        let inner = max(120, bounds.width - 20)
        let height = fieldHeight(width: inner)
        box.frame = bounds
        // The representable's plain field draws with its cell two points
        // beyond the alignment rect. The multi-line scroll view has no inset.
        let inset: CGFloat = multiline ? 0 : 2
        place(field, x: 10 - inset, y: 7, size: .init(width: inner + 2 * inset, height: height))
        if !status.isHidden {
            place(status, x: 10, y: 10 + height, size: .init(width: inner, height: status.size(forWidth: inner).height))
        }
    }
}
