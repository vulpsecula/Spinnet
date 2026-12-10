import AppKit
import SpinnetCore

final class PluginViewDetailSectionView: PageLayoutView {
    let sectionID: String
    private let titleLabel = HostLabel(style: HostTextStyle(size: 12, weight: .semibold), color: .secondaryLabelColor)
    private var copyButton: PluginViewSymbolButton?
    private var onCopy: () -> Void = {}
    private var lastContent: PluginViewSectionContent?
    private var lastLabel = ""

    private enum Body {
        case none
        case markdown(PluginMarkdownTextView, width: NSLayoutConstraint, leading: NSLayoutConstraint, top: NSLayoutConstraint)
        case loading(PluginViewLoadingView)
        case text(HostLabel)
        case failure(PluginSheetSymbolLabel)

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
                let button = PluginViewSymbolButton(symbolName: "doc.on.doc", pointSize: 11,
                                                    controlSize: .small, layoutSize: NSSize(width: 13, height: 16),
                                                    accessibilitySize: NSSize(width: 11, height: 14),
                                                    tint: .secondaryLabelColor,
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
            let view = PluginSheetSymbolLabel(message, symbol: "exclamationmark.triangle",
                                              typography: .caption, color: .systemOrange)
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

    private func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inner = max(1, width - 24)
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
            bodySize = view.size(forWidth: inner)
        }

        if placing {
            if !titleLabel.isHidden {
                place(titleLabel, x: 12, y: 10 + (headerHeight - titleSize.height) / 2, size: titleSize)
            }
            if let copyButton {
                place(copyButton, x: width - 12 - copySize.width, y: 10 + (headerHeight - copySize.height) / 2, size: copySize)
            }
            switch body {
            case .none:
                break
            case .markdown(_, _, let leading, let top):
                leading.constant = 12
                top.constant = pixelRounded(10 + headerHeight + 4)
            default:
                if let view = body.view {
                    place(view, x: 12, y: 10 + headerHeight + 4, size: bodySize)
                }
            }
        }
        return 10 + headerHeight + 4 + bodySize.height + 10
    }
}
