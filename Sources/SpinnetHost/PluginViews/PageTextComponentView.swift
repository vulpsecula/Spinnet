import AppKit
import SpinnetCore

final class PageTextComponentView: PageBoxStyleView {
    /// A text's title, after the Text and Component Style board: 12-point
    /// semibold in the field-label grey, as written.
    let heading = HostLabel(style: HostTextStyle(size: 12, weight: .semibold), color: PluginUIStyle.fieldLabel)
    private let source = HostLabel()
    private let sourceAccessibility = NSAccessibilityElement()
    private var isShowingSource = false
    private let markdown = PluginMarkdownTextView(blocks: [])
    private var markdownWidth: NSLayoutConstraint!
    private var markdownLeading: NSLayoutConstraint!
    private var markdownTop: NSLayoutConstraint!
    private var output: NSScrollView?
    /// How far a top-level code block reaches past the text lane: to the
    /// surface lane (DESIGN.md, Host panels).
    var codeOutset: CGFloat = 0 {
        didSet {
            markdown.codeOutset = codeOutset
            if codeOutset != oldValue { invalidatePageLayout() }
        }
    }
    private var outputText: String?
    private var outputStale = false
    private var fillsCard = false
    private var densityHidden = false

    override init() {
        super.init()
        source.accessibilityKind = .hidden
        sourceAccessibility.setAccessibilityRole(.staticText)
        sourceAccessibility.setAccessibilityParent(self)
        for child in [heading, source, markdown] as [NSView] { addSubview(child) }
        markdown.translatesAutoresizingMaskIntoConstraints = false
        markdownWidth = markdown.widthAnchor.constraint(equalToConstant: 1)
        markdownLeading = markdown.leadingAnchor.constraint(equalTo: leadingAnchor)
        markdownTop = markdown.topAnchor.constraint(equalTo: topAnchor)
        NSLayoutConstraint.activate([markdownWidth, markdownLeading, markdownTop])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ text: PluginPageText, override density: PluginPageTextOverride?, fillsCard: Bool, model: PluginPageModel) {
        self.fillsCard = fillsCard
        densityHidden = density?.hidden == true
        isHidden = densityHidden
        let style = density?.style ?? text.style
        boxStyle = style
        heading.text = text.title ?? ""
        heading.isHidden = text.title == nil
        let shown = model.sourceText(text.id)
        let value = shown?.text ?? density?.text ?? text.text
        let font = Self.font(style)
        let color = style?.color?.nsColor ?? .labelColor
        isShowingSource = shown != nil && !text.isOutput
        source.isHidden = !isShowingSource
        markdown.isHidden = text.isOutput || shown != nil
        if text.isOutput {
            outputText = value
            outputStale = shown?.isStale == true
            if output == nil {
                let view = PluginCommandOutputView.makeOutputView()
                addSubview(view)
                output = view
            }
            output?.isHidden = false
        } else {
            outputText = nil
            output?.isHidden = true
        }
        if !source.isHidden {
            source.text = value
            source.style = font
            source.textColor = color
            source.alphaValue = shown?.isStale == true ? 0.5 : 1
            let sourceLabel = shown.map { [text.title, $0.text, $0.isStale ? localized("out of date") : nil]
                .compactMap { $0 }.joined(separator: ", ") }
            sourceAccessibility.setAccessibilityValue(sourceLabel)
        }
        if !markdown.isHidden {
            // SwiftUI's explicit body style emphasizes Markdown with semibold.
            let bodyStyle = style?.fontSize == nil && style?.fontWeight == nil
            markdown.textStyle = .init(font: font, color: color, emphasisWeight: bodyStyle ? .semibold : nil)
            markdown.blocks = PluginViewMarkdown.parse(value)
        }
        setAccessibilityElement(text.title != nil && !densityHidden)
        setAccessibilityRole(text.title == nil ? nil : .group)
        setAccessibilityLabel(text.title)
        invalidatePageLayout()
    }

    override func accessibilityChildren() -> [Any]? {
        guard isShowingSource else { return super.accessibilityChildren() }
        sourceAccessibility.setAccessibilityFrame(source.accessibilityFrame())
        if heading.isHidden { return [sourceAccessibility] }
        return [heading, sourceAccessibility]
    }

    private static func font(_ style: PluginPageStyle?) -> HostTextStyle {
        let weight: NSFont.Weight? = switch style?.fontWeight {
        case .none: nil
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
        return HostTextStyle(size: style?.fontSize ?? NSFont.systemFontSize, weight: weight,
                             monospacedDigit: style?.monospacedDigits == true)
    }

    private func sizes(_ width: CGFloat, placing: Bool) -> NSSize {
        guard !densityHidden else { return .zero }
        let inner = max(1, width - 2 * padding)
        let title = heading.isHidden ? .zero : heading.size(forWidth: inner)
        let gap: CGFloat = heading.isHidden ? 0 : 4
        let body: NSSize
        let view: NSView
        if let outputText, let output {
            let lines = outputText.split(separator: "\n", omittingEmptySubsequences: false).count
            body = .init(width: inner, height: min(280, max(44, CGFloat(lines) * 15 + 24)))
            view = output
        } else if !source.isHidden {
            body = source.size(forWidth: inner)
            view = source
        } else {
            markdownWidth.constant = inner
            body = .init(width: inner, height: markdown.fittingSize.height)
            view = markdown
        }
        if placing {
            place(heading, x: padding, y: padding, size: title)
            if view === markdown {
                markdownLeading.constant = padding
                markdownTop.constant = padding + title.height + gap
            } else if view === output {
                // A code block reaches 8 past the text lane on each side.
                place(view, x: padding - codeOutset, y: padding + title.height + gap,
                      size: .init(width: body.width + 2 * codeOutset, height: body.height))
            } else {
                place(view, x: padding, y: padding + title.height + gap, size: body)
            }
            if let outputText, let output {
                PluginCommandOutputView.updateOutput(outputText, in: output)
                output.alphaValue = outputStale ? 0.5 : 1
            }
        }
        return .init(width: fillsCard ? width : max(title.width, body.width) + 2 * padding,
                     height: title.height + gap + body.height + 2 * padding)
    }

    override func size(forWidth width: CGFloat) -> NSSize { sizes(width, placing: false) }

    override func layout() {
        // The Markdown body is placed by constraints: set them before the
        // layout pass resolves them, or the body keeps its old top and
        // draws over the title until the next pass.
        _ = sizes(bounds.width, placing: true)
        super.layout()
    }
}
