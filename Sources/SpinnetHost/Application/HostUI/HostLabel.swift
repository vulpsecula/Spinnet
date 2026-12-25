import AppKit
import CoreText

/// Text in a Host text style, with SwiftUI's frame, line height and glyph positions.
final class HostLabel: NSView, HostEnvironmentReading, NSLayoutManagerDelegate, NSTextLayoutManagerDelegate {
    /// Where the last line is cut when it does not fit.
    enum TruncationMode { case head, middle, tail }
    /// How VoiceOver reads the text.
    enum AccessibilityKind {
        /// Static text whose value is the displayed string.
        case text
        /// A heading named by the displayed string.
        case heading
        /// An enclosing control carries the label's words.
        case hidden
    }

    var text: String { didSet { updateText() } }
    var style: HostTextStyle { didSet { updateText() } }
    var textColor: NSColor { didSet { updateText() } }
    /// Nil allows as many lines as the width needs.
    var lineLimit: Int? { didSet { updateWrapping(); updateText() } }
    var truncationMode: TruncationMode = .tail { didSet { updateText() } }
    /// .left (leading), .center or .right.
    var alignment: NSTextAlignment = .left { didSet { updateText() } }
    /// VoiceOver also reads the uppercased string.
    var isUppercased = false { didSet { updateText() } }
    /// Extra points between lines. The system font spaces its letters for
    /// each size by itself, so a label takes no tracking.
    var lineSpacing: CGFloat = HostStyle.TextStyle.wrappedLineSpacing { didSet { updateText() } }
    /// With a one-line limit, shrink to this factor before truncating.
    var minimumScaleFactor: CGFloat = 1 { didSet { updateText() } }
    /// Point-size increments used when fitting a line that can shrink.
    var fontSizingIncrement: CGFloat = 0.5 { didSet { updateText() } }
    /// Runs without a font or colour inherit the Host style and textColor.
    /// When set, its string also supplies the accessibility text.
    var attributedText: NSAttributedString? { didSet { updateText() } }
    /// Allows selecting and copying the text.
    var isSelectable = false { didSet { field.isSelectable = isSelectable } }
    /// Whether glyphs snap to Core Graphics' subpixel steps, as SwiftUI's
    /// Text draws them. The labels of SwiftUI's native bordered buttons are
    /// drawn without that snapping.
    var quantizesGlyphs = true { didSet { field.needsDisplay = true } }
    var accessibilityKind: AccessibilityKind = .text { didSet { updateAccessibility() } }

    private let field = LabelField()
    private var typesetter: CTTypesetter?
    private var measured: (width: CGFloat, text: TextLayout)?

    init(_ text: String = "", style: HostTextStyle = HostStyle.TextStyle.body, color: NSColor = .labelColor) {
        self.text = text
        self.style = style
        textColor = color
        super.init(frame: .zero)
        field.cell = LabelCell(textCell: "")
        field.owner = self
        field.isBordered = false
        field.isEditable = false
        field.isSelectable = false
        field.drawsBackground = false
        field.translatesAutoresizingMaskIntoConstraints = false
        field.setAccessibilityElement(false)
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor),
            field.trailingAnchor.constraint(equalTo: trailingAnchor),
            field.topAnchor.constraint(equalTo: topAnchor),
            field.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        updateWrapping()
        updateAccessibility()
        updateText()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// A section label in the uppercased section-label style and secondary colour.
    static func sectionLabel(_ text: String) -> HostLabel {
        let label = HostLabel(text, style: HostStyle.TextStyle.sectionLabel, color: .secondaryLabelColor)
        label.isUppercased = true
        return label
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize { textLayout(width: .infinity).size }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        hostEnvironmentDidChange()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { hostEnvironmentDidChange() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateText(refreshAccessibility: false)
    }

    /// The text's frame follows the pixel grid of the screen it is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateText(refreshAccessibility: false)
    }

    func hostEnvironmentDidChange() { updateText(refreshAccessibility: false) }

    // Some AppKit accessibility clients still use the attribute interface.
    // They must see the label's role and no backing text field.
    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityKind == .hidden ? nil : accessibilityRole()?.rawValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityFrame() -> NSRect {
        let size = textLayout(width: bounds.width).size
        let x = switch alignment {
        case .right: bounds.width - size.width
        case .center where lineLimit == 1: (bounds.width - size.width) / 2
        default: CGFloat.zero
        }
        let rect = NSRect(x: x, y: 0, width: size.width, height: size.height)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    private func updateAccessibility() {
        setAccessibilityElement(accessibilityKind != .hidden)
        switch accessibilityKind {
        case .text: setAccessibilityRole(.staticText)
        case .heading: setAccessibilityRole(NSAccessibility.Role(rawValue: "AXHeading")) // Not localized: an accessibility role identifier
        case .hidden: setAccessibilityRole(nil)
        }
        setAccessibilityChildren([])
        updateAccessibilityText()
    }

    private func updateAccessibilityText() {
        setAccessibilityLabel(accessibilityKind == .heading ? field.stringValue : nil)
        setAccessibilityValue(accessibilityKind == .text ? field.stringValue : nil)
    }

    private var fontScale: CGFloat { hostEnvironment.textScale }

    /// Text that may wrap gives way to the width around it, as AppKit's
    /// wrapping labels do, instead of widening its window to one line.
    private func updateWrapping() {
        let priority: NSLayoutConstraint.Priority = lineLimit == 1 ? .defaultHigh : .defaultLow
        setContentCompressionResistancePriority(priority, for: .horizontal)
        field.setContentCompressionResistancePriority(priority, for: .horizontal)
    }

    private func updateText(refreshAccessibility: Bool = true) {
        let attributed = NSMutableAttributedString(attributedString: attributedText ?? NSAttributedString(string: text))
        if isUppercased {
            let original = NSAttributedString(attributedString: attributed)
            original.enumerateAttributes(in: NSRange(location: 0, length: original.length)) { attributes, range, _ in
                let upper = original.attributedSubstring(from: range).string.localizedUppercase
                attributed.replaceCharacters(in: NSRange(location: attributed.length - original.length + range.location,
                                                           length: range.length),
                                             with: NSAttributedString(string: upper, attributes: attributes))
            }
        }
        let range = NSRange(location: 0, length: attributed.length)
        let font = style.nsFont(scale: fontScale)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineSpacing = lineSpacing
        attributed.enumerateAttributes(in: range) { attributes, run, _ in
            if attributes[.font] == nil { attributed.addAttribute(.font, value: font, range: run) }
            if attributes[.foregroundColor] == nil { attributed.addAttribute(.foregroundColor, value: textColor, range: run) }
        }
        attributed.addAttribute(.paragraphStyle, value: paragraph, range: range)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            typesetter = CTTypesetterCreateWithAttributedString(attributed)
        }
        measured = nil

        field.attributedStringValue = attributed
        if refreshAccessibility { updateAccessibilityText() }
        // The cell needs to be width-dependent even when the visible text
        // has one line, since minimumScaleFactor can also change its height.
        field.cell?.wraps = true
        field.cell?.lineBreakMode = .byWordWrapping
        field.invalidateIntrinsicContentSize()
        field.needsDisplay = true
        invalidateIntrinsicContentSize()
    }

    fileprivate func measure(width: CGFloat) -> NSSize { textLayout(width: width).size }

    /// The size the text takes when it may be at most `width` wide, wrapping
    /// as the line limit allows; its natural size when `width` is not
    /// positive. For layouts that size a label before giving it a frame.
    func size(forWidth width: CGFloat) -> NSSize { measure(width: width > 0 ? width : .infinity) }

    /// The first line's baseline, down from the top, when the text may be at
    /// most `width` wide: what SwiftUI aligns on `.firstTextBaseline`.
    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        textLayout(width: width > 0 ? width : .infinity).lines.first?.baseline ?? 0
    }

    /// The longest line's glyphs, without the space it breaks at.
    var usedWidth: CGFloat { textLayout(width: bounds.width).lines.map(\.width).max() ?? 0 }

    /// Where leading-aligned text draws `range`, a rectangle for each line
    /// it is on, in the label's own coordinates.
    func rects(for range: NSRange) -> [NSRect] {
        guard bounds.width > 0 else { return [] }
        return textLayout(width: bounds.width).lines.compactMap { line in
            let part = NSIntersectionRange(line.range, range)
            guard part.length > 0 else { return nil }
            let start = CTLineGetOffsetForStringIndex(line.text, part.location, nil)
            let end = CTLineGetOffsetForStringIndex(line.text, NSMaxRange(part), nil)
            return NSRect(x: start, y: line.top, width: end - start, height: line.height)
        }
    }

    // Selecting hands the text to the field editor, which lays it out
    // again. It breaks lines only where the label does, so nothing moves.
    fileprivate func breaksLine(before index: Int) -> Bool {
        textLayout(width: bounds.width).lines.contains { $0.range.location == index }
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldBreakLineByWordBeforeCharacterAt index: Int) -> Bool {
        breaksLine(before: index)
    }

    func textLayoutManager(_ manager: NSTextLayoutManager, shouldBreakLineBefore location: any NSTextLocation,
                           hyphenating: Bool) -> Bool {
        !hyphenating && breaksLine(before: manager.offset(from: manager.documentRange.location, to: location))
    }

    fileprivate func drawText(in bounds: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let layout = textLayout(width: bounds.width)
        context.saveGState()
        context.clip(to: bounds)
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        if !quantizesGlyphs {
            context.setAllowsFontSubpixelQuantization(false)
            context.setShouldSubpixelQuantizeFonts(false)
        }

        for line in layout.lines {
            let x: CGFloat
            switch alignment {
            case .center where lineLimit == 1: x = pixelRounded((bounds.width - layout.size.width) / 2)
            case .center: x = (layout.size.width - line.width) / 2
            case .right: x = bounds.width - line.width
            default: x = 0
            }
            context.textPosition = CGPoint(x: x, y: bounds.height - line.baseline)
            CTLineDraw(line.text, context)
        }
        context.restoreGState()
    }

    private func textLayout(width: CGFloat) -> TextLayout {
        if let measured, measured.width == width { return measured.text }
        let result = makeLayout(width: width)
        if width.isFinite { measured = (width, result) }
        return result
    }

    private func makeLayout(width: CGFloat) -> TextLayout {
        let string = field.attributedStringValue
        guard let typesetter, string.length > 0 else {
            return TextLayout(size: .zero, lines: [])
        }

        let scale = pixelScale
        var lines: [TextLine] = []
        var bottom: CGFloat = 0
        for line in HostLineBreaks.lines(of: string.string as NSString, typesetter: typesetter, width: width,
                                         limit: lineLimit) {
            let start = line.location, count = line.length
            let isLast = lines.count + 1 == lineLimit
            let range = CFRange(location: start, length: count)
            let fullLine = CTTypesetterCreateLine(typesetter, range)
            let line = isLast && (start + count < string.length || measureLine(fullLine) > width)
                ? lastLine(in: string, from: start, width: width) : fullLine

            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            _ = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            // SwiftUI snaps the baseline and descender to whole points
            // separately, at any pixel scale. Up to 21 pt it reserves the
            // full descender; above, it rounds it.
            let fonts = (CTLineGetGlyphRuns(line) as? [CTRun] ?? []).compactMap {
                (CTRunGetAttributes($0) as? [NSAttributedString.Key: Any])?[.font] as? NSFont
            }
            let pointSize = fonts.map(\.pointSize).max() ?? style.size * fontScale
            let baseline = ascent.rounded()
            let descender = pointSize <= 21 ? ceil(descent) : descent.rounded()
            let lineHeight = baseline + descender + leading.rounded()
            if !lines.isEmpty { bottom += lineSpacing }
            let lineWidth = measureLine(line)
            let layoutWidth = start + count < string.length && !isLast
                ? CTLineGetTypographicBounds(line, nil, nil, nil) : lineWidth
            lines.append(TextLine(text: line, range: NSRange(location: start, length: count), width: lineWidth,
                                  layoutWidth: layoutWidth, baseline: bottom + baseline,
                                  top: bottom, height: lineHeight))
            bottom += lineHeight
        }
        let textWidth = min(width, lines.map(\.layoutWidth).max() ?? 0)
        return TextLayout(size: NSSize(width: ceil(textWidth * scale) / scale, height: bottom), lines: lines)
    }

    private func measureLine(_ line: CTLine) -> CGFloat {
        CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
    }

    private func lastLine(in string: NSAttributedString, from start: Int, width: CGFloat) -> CTLine {
        let remaining = NSRange(location: start, length: string.length - start)
        let newline = (string.string as NSString).rangeOfCharacter(from: .newlines, range: remaining)
        let end = newline.location == NSNotFound ? string.length : newline.location
        let text = NSMutableAttributedString(attributedString: string.attributedSubstring(
            from: NSRange(location: start, length: end - start)
        ))
        if end < string.length {
            text.append(NSAttributedString(string: "…", attributes: string.attributes(at: start, effectiveRange: nil)))
        }
        var rendered: NSAttributedString = text
        var line = CTLineCreateWithAttributedString(rendered)
        if lineLimit == 1 && minimumScaleFactor < 1 && measureLine(line) > width {
            let baseSize = style.size * fontScale
            let step = fontSizingIncrement
            let minimum = baseSize * max(0.01, minimumScaleFactor)
            let minimumSize = step == 0.5 ? minimum : min(baseSize, ceil(minimum / step) * step)
            // Resize the font rather than the glyph outlines. System font
            // spacing can change with point size, so measure each new line.
            var size = min(baseSize, floor(baseSize * width / measureLine(line) / step) * step + step)
            repeat {
                size = max(minimumSize, min(baseSize - step, size - step))
                rendered = resize(text, by: size / baseSize)
                line = CTLineCreateWithAttributedString(rendered)
            } while measureLine(line) > width && size > minimumSize
        }
        guard measureLine(line) > width else { return line }

        let mode: CTLineTruncationType
        switch truncationMode {
        case .head: mode = .start
        case .middle: mode = .middle
        case .tail: mode = .end
        }
        let attributes = rendered.attributes(at: 0, effectiveRange: nil)
        let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
        return CTLineCreateTruncatedLine(line, width, mode, token) ?? token
    }

    private func resize(_ text: NSAttributedString, by scale: CGFloat) -> NSAttributedString {
        let resized = NSMutableAttributedString(attributedString: text)
        let baseFont = style.nsFont(scale: fontScale)
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let font = value as? NSFont else { return }
            let smaller = font == baseFont ? style.nsFont(scale: fontScale * scale)
                : NSFontManager.shared.convert(font, toSize: font.pointSize * scale)
            resized.addAttribute(.font, value: smaller, range: range)
        }
        return resized
    }

    private struct TextLayout {
        let size: NSSize
        let lines: [TextLine]
    }

    private struct TextLine {
        let text: CTLine
        let range: NSRange
        let width: CGFloat
        let layoutWidth: CGFloat
        let baseline: CGFloat
        let top: CGFloat
        let height: CGFloat
    }
}

// AppKit asks a wrapping text field's cell to measure at the width solved
// by Auto Layout, including for fittingSize queries before layout.
private final class LabelField: NSTextField {
    weak var owner: HostLabel?

    override func draw(_ dirtyRect: NSRect) {
        if currentEditor() == nil { owner?.drawText(in: bounds) }
    }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    override func isAccessibilityElement() -> Bool { false }
}

private final class LabelCell: NSTextFieldCell {
    override func cellSize(forBounds rect: NSRect) -> NSSize {
        if let owner = (controlView as? LabelField)?.owner {
            return owner.measure(width: rect.width > 0 ? rect.width : .infinity)
        }
        return super.cellSize(forBounds: rect)
    }

    override var cellSize: NSSize {
        if let owner = (controlView as? LabelField)?.owner { return owner.measure(width: .infinity) }
        return super.cellSize
    }

    // Selecting hands the text to the field editor, which insets it by its
    // line fragment padding. Its frame is widened by as much, so the text
    // stays where HostLabel drew it and wraps at the same width.
    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?,
                         start selStart: Int, length selLength: Int) {
        shareLineBreaks(with: textObj, in: controlView)
        super.select(withFrame: Self.editingFrame(rect, editor: textObj), in: controlView, editor: textObj,
                     delegate: delegate, start: selStart, length: selLength)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?,
                       event: NSEvent?) {
        shareLineBreaks(with: textObj, in: controlView)
        super.edit(withFrame: Self.editingFrame(rect, editor: textObj), in: controlView, editor: textObj,
                   delegate: delegate, event: event)
    }

    // The window lends its one field editor to every field in turn.
    override func endEditing(_ textObj: NSText) {
        super.endEditing(textObj)
        shareLineBreaks(with: textObj, in: nil)
    }

    private func shareLineBreaks(with editor: NSText, in controlView: NSView?) {
        guard let editor = editor as? NSTextView else { return }
        let owner = (controlView as? LabelField)?.owner
        // Asking for `layoutManager` first would move the editor to TextKit 1.
        if let manager = editor.textLayoutManager { manager.delegate = owner } else { editor.layoutManager?.delegate = owner }
    }

    private static func editingFrame(_ rect: NSRect, editor: NSText) -> NSRect {
        rect.insetBy(dx: -((editor as? NSTextView)?.textContainer?.lineFragmentPadding ?? 0), dy: 0)
    }
}
