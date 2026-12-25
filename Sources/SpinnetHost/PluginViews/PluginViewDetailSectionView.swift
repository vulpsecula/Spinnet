import AppKit
import SpinnetCore

final class PluginViewDetailSectionView: PageLayoutView {
    let sectionID: String
    /// The Detail board: a section title is 12-point semibold in the field
    /// label's colour, as a form field's label.
    let titleLabel = HostLabel(style: HostTextStyle(size: 12, weight: .semibold), color: PluginUIStyle.fieldLabel)
    private(set) var copyButton: PluginViewSymbolButton?
    private var onCopy: () -> Void = {}
    private var lastContent: PluginViewSectionContent?
    private var lastLabel = ""

    private enum Body {
        case none
        case markdown(PluginMarkdownTextView, width: NSLayoutConstraint, leading: NSLayoutConstraint, top: NSLayoutConstraint)
        case loading(PluginViewLoadingView)
        case text(HostLabel)
        case failure(PluginViewFailureBox)

        var view: NSView? {
            switch self {
            case .none: return nil
            case .markdown(let view, _, _, _): return view
            case .loading(let view): return view
            case .text(let view): return view
            case .failure(let view): return view
            }
        }
    }

    private var body: Body = .none
    var bodyView: NSView? { body.view }

    init(sectionID: String) {
        self.sectionID = sectionID
        super.init()
        titleLabel.accessibilityKind = .hidden
        addSubview(titleLabel)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(section: PluginViewSection, at index: Int, content: PluginViewSectionContent, onCopy: @escaping () -> Void) {
        self.onCopy = onCopy
        let label = PluginViewModel.label(of: section, at: index)
        setAccessibilityLabel(label)

        titleLabel.text = section.title ?? ""
        titleLabel.isHidden = section.title == nil

        if content.copyableText != nil {
            let copyLabel = PluginViewModel.copyLabel(of: section, at: index)
            if let button = copyButton {
                button.update(help: localized("Copy"), accessibilityLabel: copyLabel)
            } else {
                // The Detail board: a 24-point round button, a 13-point glyph.
                let button = PluginViewSymbolButton(icon: .copy, side: Self.copySide, glyphSize: 13,
                                                    help: localized("Copy"), accessibilityLabel: copyLabel) { [weak self] in
                    self?.onCopy()
                }
                addSubview(button)
                copyButton = button
            }
        } else {
            copyButton?.removeFromSuperview()
            copyButton = nil
        }

        if content != lastContent || label != lastLabel {
            updateBody(content: content, label: label)
            lastContent = content
            lastLabel = label
        }

        var accessible: [NSView] = []
        if let copyButton { accessible.append(copyButton) }
        if let bodyView = body.view { accessible.append(bodyView) }
        setAccessibilityChildren(accessible)
        invalidatePageLayout()
    }

    private func updateBody(content: PluginViewSectionContent, label: String) {
        switch (body, content) {
        case (.markdown(let view, _, _, _), .markdown(let blocks)):
            view.blocks = blocks
            return
        case (.loading(let view), .fetched(.loading)):
            view.update(label: localized("\(label) is loading"))
            return
        case (.text(let view), .fetched(.text(let text))),
             (.text(let view), .fetched(.delivered(let text))):
            view.text = text
            return
        default:
            break
        }

        body.view?.removeFromSuperview()
        switch content {
        case .markdown(let blocks):
            let view = PluginMarkdownTextView(blocks: blocks)
            view.codeOutset = Self.sideInset
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            let width = view.widthAnchor.constraint(equalToConstant: 1)
            let leading = view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12)
            let top = view.topAnchor.constraint(equalTo: topAnchor, constant: 14)
            NSLayoutConstraint.activate([width, leading, top])
            body = .markdown(view, width: width, leading: leading, top: top)
        case .fetched(.loading):
            let view = PluginViewLoadingView(label: localized("\(label) is loading"))
            addSubview(view)
            body = .loading(view)
        case .fetched(.text(let text)), .fetched(.delivered(let text)):
            let view = HostLabel(text)
            view.isSelectable = true
            addSubview(view)
            body = .text(view)
        case .fetched(.failed(let message)):
            let view = PluginViewFailureBox(message)
            addSubview(view)
            body = .failure(view)
        }
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        NSSize(width: width, height: arrange(width: width, placing: false))
    }

    override func layout() {
        _ = arrange(width: bounds.width, placing: true)
        super.layout()
    }

    /// A section's content sits 8 in from its detail card's sides, on the
    /// panel's 16 lane (DESIGN.md, Host panels).
    static let sideInset: CGFloat = 8
    static let copySide: CGFloat = 24

    private func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let side = Self.sideInset
        let inner = max(1, width - 2 * side)
        let copySize = copyButton?.intrinsicContentSize ?? .zero
        let titleMaxWidth = copyButton == nil ? inner : max(1, inner - copySize.width - 8)
        let titleSize = titleLabel.isHidden ? .zero : titleLabel.size(forWidth: titleMaxWidth)
        let headerHeight = max(titleSize.height, copySize.height)

        let bodySize: NSSize
        switch body {
        case .none:
            bodySize = .zero
        case .markdown(let view, let widthConstraint, _, _):
            widthConstraint.constant = inner
            bodySize = NSSize(width: inner, height: view.fittingSize.height)
        case .loading(let view):
            bodySize = view.size(forWidth: inner)
        case .text(let view):
            bodySize = view.size(forWidth: inner)
        case .failure(let view):
            bodySize = view.size(forWidth: width)
        }

        if placing {
            if !titleLabel.isHidden {
                place(titleLabel, x: side, y: 10 + (headerHeight - titleSize.height) / 2, size: titleSize)
            }
            if let copyButton {
                place(copyButton, x: width - side - copySize.width, y: 10 + (headerHeight - copySize.height) / 2, size: copySize)
            }
            switch body {
            case .none:
                break
            case .markdown(_, _, let leading, let top):
                leading.constant = side
                top.constant = pixelRounded(10 + headerHeight + 4)
            default:
                if case .failure(let view) = body {
                    // The failure's box reaches the card's edge, its text on the lane.
                    place(view, x: 0, y: 10 + headerHeight + 4, size: NSSize(width: width, height: bodySize.height))
                } else if let view = body.view {
                    place(view, x: side, y: 10 + headerHeight + 4, size: bodySize)
                }
            }
        }
        return 10 + headerHeight + 4 + bodySize.height + 10
    }
}

/// A fetched section that failed, after the Detail board: the message in
/// the failed colour beside a filled warning circle, on a faint red box
/// that reaches the detail card's edges while the text keeps the lane.
final class PluginViewFailureBox: HostView {
    let glyph = HostIconView(.circleAlert.solid, size: 16, color: PluginUIStyle.Progress.failedText)
    let label: HostLabel
    static let padding: CGFloat = 8
    static let gap: CGFloat = 8

    init(_ message: String) {
        label = HostLabel(message, color: PluginUIStyle.Progress.failedText)
        super.init()
        label.accessibilityKind = .hidden
        addSubview(glyph)
        addSubview(label)
        layer?.cornerRadius = PluginUIStyle.surfaceRadius
        layer?.cornerCurve = .continuous
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(message)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.faded(PluginUIStyle.Progress.failed, effectiveAppearance.isDark ? 0.16 : 0.09).cgColor
    }

    private var textX: CGFloat { Self.padding + glyph.size + Self.gap }

    func size(forWidth width: CGFloat) -> NSSize {
        let text = label.size(forWidth: max(1, width - textX - Self.padding))
        return NSSize(width: width, height: max(glyph.size, text.height) + 2 * Self.padding)
    }

    override func layout() {
        super.layout()
        let text = label.size(forWidth: max(1, bounds.width - textX - Self.padding))
        let row = max(glyph.size, text.height)
        glyph.frame = NSRect(x: Self.padding, y: pixelRounded(Self.padding + (row - glyph.size) / 2),
                             width: glyph.size, height: glyph.size)
        label.frame = NSRect(x: textX, y: pixelRounded(Self.padding + (row - text.height) / 2),
                             width: text.width, height: text.height)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        attribute == .children ? [] : super.accessibilityAttributeValue(attribute)
    }

    override func accessibilityChildren() -> [Any]? { [] }
}
