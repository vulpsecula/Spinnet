import AppKit
import SpinnetCore

extension PluginViewMarkdown {
    /// A paragraph's runs as attributed text: bold, italic, code in the
    /// monospaced system font, and links (the link attribute), on `font`
    /// in `color`. It draws as SwiftUI's Text does with the
    /// inlinePresentationIntent that PluginViewMarkdownText sets.
    static func attributedString(_ runs: [Inline], font: NSFont, color: NSColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in runs {
            let text: String
            let style: Style
            let link: URL?
            switch run {
            case .text(let value, let traits):
                (text, style, link) = (value, traits, nil)
            case .link(let value, let url, let traits):
                (text, style, link) = (value, traits, url)
            }
            var runFont = style.contains(.code) ? NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular) : font
            if style.contains(.bold) { runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .boldFontMask) }
            if style.contains(.italic) { runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .italicFontMask) }

            var attributes: [NSAttributedString.Key: Any] = [.font: runFont, .foregroundColor: color]
            if let link {
                attributes[.link] = link
                attributes[.foregroundColor] = NSColor.linkColor
            }
            result.append(NSAttributedString(string: text, attributes: attributes))
        }
        return result
    }
}

extension HostEnvironment {
    /// The enclosing Plugin View or View Page supplies its model's open
    /// action so Markdown links use the same Capability checks as View Actions.
    var pluginOpenURL: ((URL) -> Void)? {
        get { self[PluginOpenURLKey.self].action }
        set { self[PluginOpenURLKey.self] = PluginOpenURLKey.Handler(action: newValue) }
    }
}

private enum PluginOpenURLKey: HostEnvironmentKey {
    struct Handler { let action: ((URL) -> Void)? }
    static let defaultValue = Handler(action: nil)
}

/// SwiftUI's PluginViewMarkdownText:
/// - Blocks are stacked 6 points apart, filling the width at the leading
///   edge.
/// - Paragraphs wrap and are selectable; links open on click.
/// - Code blocks are in the monospaced callout font, selectable, 8 points
///   in, on a 6-point-radius fill of the quaternary label colour at 0.4.
///   They scroll sideways when wider than the view, and are read to
///   VoiceOver by their code.
final class PluginMarkdownTextView: HostView {
    var blocks: [PluginViewMarkdown.Block] { didSet { if oldValue != blocks { rebuild() } } }
    private let column = NSStackView()

    init(blocks: [PluginViewMarkdown.Block]) {
        self.blocks = blocks
        super.init()
        setAccessibilityElement(false)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 6
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func rebuild() {
        for view in column.arrangedSubviews { view.removeFromSuperview() }
        for block in blocks {
            let view: NSView
            switch block {
            case .paragraph(let runs):
                view = MarkdownParagraph(runs)
            case .code(let code):
                view = MarkdownCodeBlock(code)
            }
            column.addArrangedSubview(view)
            view.trailingAnchor.constraint(equalTo: column.trailingAnchor).isActive = true
        }
    }
}

private final class MarkdownParagraph: HostView, NSGestureRecognizerDelegate {
    private let label = HostLabel()
    private let runs: [PluginViewMarkdown.Inline]
    private let storage = NSTextStorage()
    private let textLayout = NSLayoutManager()
    private let textContainer = NSTextContainer()
    private var links: [MarkdownLink] = []
    private var textScale: CGFloat?

    init(_ runs: [PluginViewMarkdown.Inline]) {
        self.runs = runs
        super.init()
        setAccessibilityElement(false)
        label.isSelectable = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        textContainer.lineFragmentPadding = 0
        textLayout.addTextContainer(textContainer)
        storage.addLayoutManager(textLayout)
        let click = NSClickGestureRecognizer(target: self, action: #selector(openLink(_:)))
        click.delegate = self
        click.delaysPrimaryMouseButtonEvents = true
        addGestureRecognizer(click)
        hostEnvironmentDidChange()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hostEnvironmentDidChange() {
        let scale = hostEnvironment.textScale
        guard textScale != scale else { return }
        textScale = scale
        let font = HostStyle.TextStyle.body.nsFont(scale: scale)
        let text = PluginViewMarkdown.attributedString(runs, font: font, color: .labelColor)
        storage.setAttributedString(text)
        let display = NSMutableAttributedString(attributedString: text)
        // Link activation goes through the Host's View Action, including
        // while AppKit's field editor owns the selection.
        display.removeAttribute(.link, range: NSRange(location: 0, length: display.length))
        label.attributedText = display
        links.removeAll()
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let url = value as? URL else { return }
            let link = MarkdownLink(url: url, range: range, paragraph: self)
            link.setAccessibilityLabel((text.string as NSString).substring(with: range))
            link.setAccessibilityParent(label)
            links.append(link)
        }
        label.setAccessibilityChildren(links)
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        link(at: convert(event.locationInWindow, from: nil)) != nil
    }

    @objc private func openLink(_ click: NSClickGestureRecognizer) {
        if let link = link(at: click.location(in: self)) { open(link.url) }
    }

    private func link(at point: NSPoint) -> MarkdownLink? {
        links.first { link in rects(for: link.range).contains { $0.contains(point) } }
    }

    fileprivate func rects(for range: NSRange) -> [NSRect] {
        guard bounds.width > 0 else { return [] }
        if textContainer.containerSize.width != bounds.width {
            textContainer.containerSize = NSSize(width: bounds.width, height: CGFloat(Float.greatestFiniteMagnitude))
        }
        let glyphs = textLayout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rects: [NSRect] = []
        textLayout.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                           in: textContainer) { rect, _ in
            rects.append(rect)
        }
        return rects
    }

    fileprivate func open(_ url: URL) {
        hostEnvironment.pluginOpenURL?(url)
    }
}

private final class MarkdownLink: NSAccessibilityElement {
    let url: URL
    let range: NSRange
    private weak var paragraph: MarkdownParagraph?

    init(url: URL, range: NSRange, paragraph: MarkdownParagraph) {
        self.url = url
        self.range = range
        self.paragraph = paragraph
        super.init()
        setAccessibilityRole(.link)
    }

    override func isAccessibilityEnabled() -> Bool {
        paragraph?.hostEnvironment.pluginOpenURL != nil
    }

    override func accessibilityFrame() -> NSRect {
        guard let paragraph, let window = paragraph.window,
              let frame = paragraph.rects(for: range).reduce(nil as NSRect?, { $0?.union($1) ?? $1 }) else {
            return .zero
        }
        return window.convertToScreen(paragraph.convert(frame, to: nil))
    }

    override func accessibilityPerformPress() -> Bool {
        guard isAccessibilityEnabled() else { return false }
        paragraph?.open(url)
        return true
    }
}

private final class MarkdownCodeBlock: HostView {
    private let scroll = NSScrollView()
    private let document = HostView()
    private let label: HostLabel
    private let inset: CGFloat = 8

    init(_ code: String) {
        label = HostLabel(code, style: HostTextStyle(size: 12, design: .monospaced))
        super.init()
        label.isSelectable = true
        setAccessibilityElement(false)
        scroll.hasHorizontalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.setAccessibilityLabel(code)
        scroll.documentView = document
        document.addSubview(label)
        addSubview(scroll)
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let size = label.intrinsicContentSize
        return NSSize(width: size.width + 2 * inset, height: size.height + 2 * inset)
    }

    override func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let size = intrinsicContentSize
        scroll.frame = bounds
        document.frame.size = NSSize(width: max(bounds.width, size.width), height: size.height)
        label.frame = NSRect(origin: NSPoint(x: inset, y: inset),
                             size: NSSize(width: size.width - 2 * inset, height: size.height - 2 * inset))
    }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.faded(.quaternaryLabelColor, 0.4).cgColor
    }
}
