import AppKit
import SpinnetCore

extension NSAttributedString.Key {
    /// Marks a run of inline code, drawn on the code fill.
    static let pluginInlineCode = NSAttributedString.Key("SpinnetPluginInlineCode") // Not localized: an attribute key
}

private func lastCharacter(of text: NSAttributedString) -> NSRange {
    (text.string as NSString).rangeOfComposedCharacterSequence(at: text.length - 1)
}

extension PluginViewMarkdown {
    /// A paragraph's runs as attributed text: bold, italic, code in the
    /// monospaced system font, and links (the link attribute), on `font`
    /// in `color`. It draws as SwiftUI's Text does with the
    /// inlinePresentationIntent that PluginViewMarkdownText sets.
    static func attributedString(_ runs: [Inline], font: NSFont, color: NSColor,
                                 emphasisFont: NSFont? = nil) -> NSAttributedString {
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
            if style.contains(.bold) {
                if let emphasisFont, !style.contains(.code) {
                    runFont = emphasisFont
                } else {
                    runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .boldFontMask)
                }
            }
            if style.contains(.italic) { runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .italicFontMask) }

            var attributes: [NSAttributedString.Key: Any] = [.font: runFont, .foregroundColor: color]
            if let link {
                attributes[.link] = link
                attributes[.foregroundColor] = NSColor.linkColor
            }
            // Room for the inline code fill's 4-point padding on each side.
            let isCode = style.contains(.code) && !text.isEmpty
            if isCode {
                attributes[.pluginInlineCode] = true
                if result.length > 0 { result.addAttribute(.kern, value: PluginUIStyle.inlineCodePadding, range: lastCharacter(of: result)) }
            }
            result.append(NSAttributedString(string: text, attributes: attributes))
            if isCode { result.addAttribute(.kern, value: PluginUIStyle.inlineCodePadding, range: lastCharacter(of: result)) }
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
/// - Code blocks are 12-point monospaced, selectable, on the code fill with
///   radius 14 (a surface, DESIGN.md Host panels). The fill reaches
///   `codeOutset` past the view's sides, and the code sits 8 inside the
///   fill. They scroll sideways when wider than the view, and are read to
///   VoiceOver by their code.
final class PluginMarkdownTextView: HostView {
    struct TextStyle: Equatable {
        var font: HostTextStyle
        var color: NSColor
        var emphasisWeight: NSFont.Weight?
    }

    var textStyle: TextStyle? {
        didSet {
            guard oldValue != textStyle else { return }
            for block in column.arrangedSubviews {
                if let paragraph = block as? MarkdownParagraph {
                    paragraph.textStyle = textStyle
                } else if let code = block as? MarkdownCodeBlock {
                    code.textColor = textStyle?.color ?? .labelColor
                }
            }
        }
    }

    var blocks: [PluginViewMarkdown.Block] { didSet { if oldValue != blocks { rebuild() } } }
    /// How far a code block's fill reaches past the text on each side: to
    /// the surface lane when the text is on the panel's text lane.
    var codeOutset: CGFloat = 0 {
        didSet {
            for case let code as MarkdownCodeBlock in column.arrangedSubviews { code.outset = codeOutset }
        }
    }
    private let column = NSStackView()

    init(blocks: [PluginViewMarkdown.Block]) {
        self.blocks = blocks
        super.init()
        setAccessibilityElement(false)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HostStyle.Settings.Space.s2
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
                view = MarkdownParagraph(runs, textStyle: textStyle)
            case .code(let code):
                let block = MarkdownCodeBlock(code, textColor: textStyle?.color ?? .labelColor)
                block.outset = codeOutset
                view = block
            }
            column.addArrangedSubview(view)
            view.trailingAnchor.constraint(equalTo: column.trailingAnchor).isActive = true
        }
    }
}

final class MarkdownParagraph: HostView, NSGestureRecognizerDelegate {
    private let label = HostLabel()
    private let runs: [PluginViewMarkdown.Inline]
    private let storage = NSTextStorage()
    private let textLayout = NSLayoutManager()
    private let textContainer = NSTextContainer()
    private var links: [MarkdownLink] = []
    private var codeRanges: [NSRange] = []
    private(set) var codeFills: [CALayer] = []
    private let paragraphAccessibility = NSAccessibilityElement()
    private var usesParagraphAccessibility = false
    private var textScale: CGFloat?
    var textStyle: PluginMarkdownTextView.TextStyle? {
        didSet {
            textScale = nil
            hostEnvironmentDidChange()
        }
    }

    init(_ runs: [PluginViewMarkdown.Inline], textStyle: PluginMarkdownTextView.TextStyle?) {
        self.runs = runs
        self.textStyle = textStyle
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
        let style = textStyle?.font ?? HostStyle.TextStyle.body
        let emphasis = textStyle?.emphasisWeight.map { weight in
            var emphasis = style
            emphasis.weight = weight
            return emphasis.nsFont(scale: scale)
        }
        let text = PluginViewMarkdown.attributedString(runs, font: style.nsFont(scale: scale),
                                                       color: textStyle?.color ?? .labelColor, emphasisFont: emphasis)
        storage.setAttributedString(text)
        let display = NSMutableAttributedString(attributedString: text)
        // Link activation goes through the Host's View Action, including
        // while AppKit's field editor owns the selection.
        display.removeAttribute(.link, range: NSRange(location: 0, length: display.length))
        label.attributedText = display
        usesParagraphAccessibility = textStyle != nil && text.string.contains(where: \.isNewline)
        label.accessibilityKind = usesParagraphAccessibility ? .hidden : .text
        paragraphAccessibility.setAccessibilityRole(.staticText)
        paragraphAccessibility.setAccessibilityValue(text.string)
        paragraphAccessibility.setAccessibilityParent(self)
        links.removeAll()
        codeRanges.removeAll()
        text.enumerateAttribute(.pluginInlineCode, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if value != nil { codeRanges.append(range) }
        }
        needsLayout = true
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let url = value as? URL else { return }
            let link = MarkdownLink(url: url, range: range, paragraph: self)
            link.setAccessibilityLabel((text.string as NSString).substring(with: range))
            link.setAccessibilityParent(usesParagraphAccessibility ? paragraphAccessibility : label)
            links.append(link)
        }
        if usesParagraphAccessibility {
            paragraphAccessibility.setAccessibilityChildren(links)
        } else {
            label.setAccessibilityChildren(links)
        }
    }

    /// Inline code sits on the code fill with radius 4, 4 past its text on
    /// each side (the Text and Component Style board).
    override func layout() {
        super.layout()
        let frames = codeRanges.flatMap { rects(for: $0) }.map { rect in
            // The rect already takes in the kern after the last character.
            NSRect(x: rect.minX - PluginUIStyle.inlineCodePadding, y: rect.minY,
                   width: rect.width + PluginUIStyle.inlineCodePadding, height: rect.height)
        }
        withoutLayerActions {
            while codeFills.count > frames.count { codeFills.removeLast().removeFromSuperlayer() }
            while codeFills.count < frames.count {
                let fill = CALayer()
                fill.cornerRadius = PluginUIStyle.inlineCodeRadius
                fill.cornerCurve = .continuous
                layer?.insertSublayer(fill, at: 0)
                codeFills.append(fill)
            }
            for (fill, frame) in zip(codeFills, frames) { fill.frame = frame }
        }
        refreshLayerColors()
    }

    override func updateLayerColors() {
        for fill in codeFills { fill.backgroundColor = PluginUIStyle.codeFill.cgColor }
    }

    override func accessibilityChildren() -> [Any]? {
        guard usesParagraphAccessibility, bounds.width > 0 else { return super.accessibilityChildren() }
        prepareTextLayout()
        // The text's drawing frame preserves advances at line breaks. The
        // accessibility frame covers the used text, excluding those advances.
        var frame = label.accessibilityFrame()
        frame.size.width = pixelRounded(textLayout.usedRect(for: textContainer).width, .up)
        paragraphAccessibility.setAccessibilityFrame(frame)
        return [paragraphAccessibility]
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        link(at: convert(event.locationInWindow, from: nil)) != nil
    }

    /// Selectable text follows the pointer with recognizers of its own, which
    /// would otherwise win the click.
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: NSGestureRecognizer) -> Bool { true }

    @objc private func openLink(_ click: NSClickGestureRecognizer) {
        if let link = link(at: click.location(in: self)) { open(link.url) }
    }

    private func link(at point: NSPoint) -> MarkdownLink? {
        links.first { link in rects(for: link.range).contains { $0.contains(point) } }
    }

    fileprivate func rects(for range: NSRange) -> [NSRect] {
        guard bounds.width > 0 else { return [] }
        prepareTextLayout()
        let glyphs = textLayout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rects: [NSRect] = []
        textLayout.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                           in: textContainer) { rect, _ in
            rects.append(rect)
        }
        return rects
    }

    private func prepareTextLayout() {
        if textContainer.containerSize.width != bounds.width {
            textContainer.containerSize = NSSize(width: bounds.width, height: CGFloat(Float.greatestFiniteMagnitude))
        }
        textLayout.ensureLayout(for: textContainer)
    }

    fileprivate func open(_ url: URL) {
        hostEnvironment.pluginOpenURL?(url)
    }
}

fileprivate final class MarkdownLink: NSAccessibilityElement {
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

final class MarkdownCodeBlock: HostView {
    private let scroll = NSScrollView()
    let fill = CALayer()
    var outset: CGFloat = 0 { didSet { invalidateIntrinsicContentSize(); needsLayout = true } }
    private let document = HostView()
    private let label: HostLabel
    private let inset: CGFloat = 8

    var textColor: NSColor {
        get { label.textColor }
        set { label.textColor = newValue }
    }

    init(_ code: String, textColor: NSColor) {
        label = HostLabel(code, style: HostTextStyle(size: 12, design: .monospaced), color: textColor)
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
        fill.cornerRadius = PluginUIStyle.surfaceRadius
        fill.cornerCurve = .continuous
        layer?.insertSublayer(fill, at: 0)
        layer?.masksToBounds = false
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The code's inset from the block's own sides: 8 inside the fill.
    private var sideInset: CGFloat { max(0, inset - outset) }

    override var intrinsicContentSize: NSSize {
        let size = label.intrinsicContentSize
        return NSSize(width: size.width + 2 * sideInset, height: size.height + 2 * inset)
    }

    override func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let size = intrinsicContentSize
        withoutLayerActions { fill.frame = bounds.insetBy(dx: -outset, dy: 0) }
        scroll.frame = bounds
        document.frame.size = NSSize(width: max(bounds.width, size.width), height: size.height)
        label.frame = NSRect(origin: NSPoint(x: sideInset, y: inset),
                             size: NSSize(width: size.width - 2 * sideInset, height: size.height - 2 * inset))
    }

    override func updateLayerColors() {
        fill.backgroundColor = PluginUIStyle.codeFill.cgColor
    }
}
