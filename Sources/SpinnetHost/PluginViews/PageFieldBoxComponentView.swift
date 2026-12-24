import AppKit
import SpinnetCore

final class PageFieldBoxComponentView: PageLayoutView {
    let box = PluginFieldBoxView()
    private let status = HostLabel(style: HostTextStyle(size: 12, weight: .medium), color: .secondaryLabelColor)
    private let field: NSView
    private let coordinator: NSObject
    private let multiline: Bool
    /// The magnifying glass before a collection's search field, as the
    /// Fields and Grid boards draw it.
    let searchGlyph = NSImageView()
    private var searches = false

    init(field: NSView, coordinator: NSObject, multiline: Bool) {
        self.field = field
        self.coordinator = coordinator
        self.multiline = multiline
        super.init()
        status.lineLimit = 1
        status.truncationMode = .middle
        status.accessibilityKind = .hidden
        searchGlyph.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
        searchGlyph.contentTintColor = PluginUIStyle.List.secondary
        searchGlyph.setAccessibilityElement(false)
        searchGlyph.isHidden = true
        for view in [box, searchGlyph, field, status] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// `amongSeveral`: the page has other fields to type in.
    func update(status: String?, accent: PluginViewAccent?, focused: Bool, amongSeveral: Bool, searches: Bool = false) {
        if self.searches != searches {
            self.searches = searches
            searchGlyph.isHidden = !searches
            needsLayout = true
        }
        self.status.text = status ?? ""
        self.status.textColor = accent?.statusColor ?? .secondaryLabelColor
        self.status.isHidden = status == nil
        box.accent = accent
        box.ringsWhenFocused = amongSeveral && !searches
        box.focused = focused
        invalidatePageLayout()
    }

    /// Room for the search glyph and the 4 points after it (DESIGN.md,
    /// the grid: a glyph sits 4 from its own label).
    static let glyphGap = HostStyle.Settings.Space.s1
    private var leadingGlyph: CGFloat { searches ? 15 + Self.glyphGap : 0 }

    /// A multi-line field's text view keeps its own line padding and a
    /// 4-point text inset; the scroll view sits that much closer to the box's
    /// edges, so its text is 10 in and 6 down like a one-line field's.
    static var multilineOutset: NSSize {
        NSSize(width: NSTextContainer().lineFragmentPadding,
               height: FocusMovingTextEditor.inset.height)
    }

    private var verticalInset: CGFloat {
        PluginUIStyle.fieldVerticalInset - (multiline ? Self.multilineOutset.height : 0)
    }

    private var statusHeight: (CGFloat) -> CGFloat {
        { [status] width in status.isHidden ? 0 : 1 + status.size(forWidth: width).height }
    }

    /// The box, status included, is at least the multi-line minimum tall,
    /// as on the Fields and Pages-Dark boards.
    private func fieldHeight(width: CGFloat) -> CGFloat {
        guard multiline, let scroll = field as? NSScrollView, let text = scroll.documentView as? NSTextView else {
            return field.intrinsicContentSize.height
        }
        let outset = Self.multilineOutset
        return max(PageMultilineTextField.minimumHeight - 2 * verticalInset - statusHeight(width),
                   FocusMovingTextEditor.idealHeight(of: text.string, width: width + 2 * outset.width,
                                                     maximum: PageMultilineTextField.maximumHeight))
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let width = max(140, width)
        let inner = width - 20 - leadingGlyph
        let statusHeight = status.isHidden ? 0 : 1 + status.size(forWidth: inner).height
        return .init(width: width, height: 2 * verticalInset + fieldHeight(width: inner) + statusHeight)
    }

    override func layout() {
        super.layout()
        let inner = max(120, bounds.width - 20 - leadingGlyph)
        let height = fieldHeight(width: inner)
        box.frame = bounds
        // The representable's plain field draws with its cell two points
        // beyond the alignment rect. The multi-line scroll view has no inset.
        let inset: CGFloat = multiline ? Self.multilineOutset.width : 2
        place(field, x: 10 + leadingGlyph - inset, y: verticalInset, size: .init(width: inner + 2 * inset, height: height))
        if searches { place(searchGlyph, x: 10, y: verticalInset + (height - 15) / 2, size: .init(width: 15, height: 15)) }
        if !status.isHidden {
            place(status, x: 10 + leadingGlyph, y: verticalInset + 1 + height, size: .init(width: inner, height: status.size(forWidth: inner).height))
        }
    }
}
