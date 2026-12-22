import AppKit
import SpinnetCore

final class ClipboardHistoryCopyCellView: NSTableCellView, NSViewToolTipOwner {
    private typealias Controls = ClipboardHistoryControls
    private let kindIcon = HostIconView(.textAa, size: 20, color: .secondaryLabelColor)
    private let tile = ClipboardHistoryRowIconView()
    private let title = ClipboardHistoryControls.label(color: .labelColor, lines: 5)
    private let overview = ClipboardHistoryControls.label(style: ClipboardHistoryControls.callout, lines: 4)
    private let age = ClipboardHistoryControls.label(style: ClipboardHistoryControls.caption)
    private var captions: [HostLabel] = []
    private var application: HostLabel?
    private var applicationTooltip: String?
    private var applicationTooltipTag: NSView.ToolTipTag?
    private var copy: ClipboardHistoryCopy?
    private var previewTask: Task<Void, Never>?
    private var tracking: NSTrackingArea?
    private var hovering = false
    private var selected = false
    private var loadPreview: ((UUID) async -> NSImage?)?
    private var previewDidLoad: (() -> Void)?
    private lazy var openButton = ClipboardHistoryButton(small: true) {}

    override var isFlipped: Bool { true }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { openButton.cell?.backgroundStyle = .normal }
    }

    init() {
        super.init(frame: .zero)
        for view in [kindIcon, tile, title, overview, openButton] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit { previewTask?.cancel() }

    func configure(copy: ClipboardHistoryCopy, selected: Bool, minute: Date, open: (() -> Void)?,
                   loadPreview: ((UUID) async -> NSImage?)?, previewDidLoad: @escaping () -> Void) {
        self.selected = selected
        tile.open = open
        openButton.onPress = open ?? {}
        openButton.isHidden = open == nil || !(selected || hovering)
        guard let entry = ClipboardHistoryCopyPresentation(copy: copy).primary else { return }
        let image = entry.contentType == .image
        tile.open = image ? open : nil
        updateAge(minute, copiedAt: entry.copiedAt)
        guard copy != self.copy else { return }
        previewTask?.cancel()
        previewTask = nil
        self.copy = copy
        self.loadPreview = image ? loadPreview : nil
        self.previewDidLoad = previewDidLoad
        let presentation = ClipboardHistoryCopyPresentation(copy: copy)
        let date = entry.copiedAt.formatted(date: .abbreviated, time: .shortened)
        toolTip = date
        tile.setAccessibilityHelp(date)
        tile.show(entry, multipleFiles: presentation.fileCount > 1)
        kindIcon.icon = tile.kindIcon
        tile.isHidden = !image
        let text = Self.rowText(presentation, entry: entry)
        title.text = text.title
        title.style = text.style
        title.lineLimit = text.lines
        title.setAccessibilityHelp(date)
        overview.text = text.overview ?? ""
        overview.isHidden = text.overview == nil
        overview.setAccessibilityHelp(date)

        let action = image ? localized("View") : localized("Edit")
        openButton.title = action
        openButton.accessibleName = action
        openButton.accessibleHelp = date
        openButton.toolTip = image ? localized("View the image (Space)") : localized("Edit the text (Space)")
        captions.forEach { $0.removeFromSuperview() }
        captions = [caption(ClipboardHistoryTextPresentation(entry: entry).typeLabel)]
        if let preview = entry.imagePreview {
            let number = IntegerFormatStyle<Int>.number.locale(HostLocalization.locale)
            captions += [caption("·"), Controls.label("\(preview.pixelWidth.formatted(number)) × \(preview.pixelHeight.formatted(number))",
                                                     style: HostTextStyle(size: 12, monospacedDigit: true))]
        }
        let app = caption(entry.sourceApplicationName)
        application = app
        applicationTooltip = entry.sourceBundleIdentifier
        applicationTooltipTag = nil
        captions += [caption("·"), app, caption("·"), age]
        for label in captions {
            label.setAccessibilityHelp(date)
            addSubview(label)
        }
        startPreviewIfNeeded()
        needsLayout = true
    }

    func updateSelection(_ selected: Bool) {
        self.selected = selected
        updateButton()
    }

    func updateAge(_ minute: Date) {
        guard let copy, let entry = ClipboardHistoryCopyPresentation(copy: copy).primary else { return }
        updateAge(minute, copiedAt: entry.copiedAt)
    }

    private func updateAge(_ minute: Date, copiedAt: Date) {
        age.text = ClipboardHistoryAge.label(for: copiedAt, now: minute)
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            previewTask?.cancel()
            previewTask = nil
            hovering = false
            updateButton()
        } else {
            startPreviewIfNeeded()
        }
    }

    private func startPreviewIfNeeded() {
        guard window != nil, previewTask == nil, let loadPreview, let id = copy?.id else { return }
        previewTask = Task { [weak self] in
            let preview = await loadPreview(id)
            guard !Task.isCancelled, let self, self.copy?.id == id else { return }
            self.loadPreview = nil
            self.previewTask = nil
            if let preview {
                self.tile.showPreview(preview)
                self.needsLayout = true
                self.previewDidLoad?()
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        updateButton()
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        updateButton()
    }

    override func layout() {
        super.layout()
        guard let copy, let entry = ClipboardHistoryCopyPresentation(copy: copy).primary else { return }
        let tileSize = tile.intrinsicContentSize
        let y: CGFloat = 10
        let leading = Self.glyphLeading
        let showsPreview = !tile.isHidden && tileSize == ClipboardHistoryRowIconView.imageSize
        kindIcon.frame = NSRect(x: leading, y: (bounds.height - 20) / 2, width: 20, height: 20)
        tile.frame = NSRect(x: leading + 36, y: (bounds.height - tileSize.height) / 2, width: tileSize.width, height: tileSize.height)
        tile.alphaValue = showsPreview ? 1 : 0
        let buttonSize = openButton.intrinsicContentSize
        let textX = leading + 36 + (showsPreview ? tileSize.width + 12 : 0)
        let textWidth = max(0, bounds.width - textX - (ClipboardHistoryDetail.opens(copy) ? buttonSize.width + Self.buttonGap : 0))
        let text = Self.rowText(ClipboardHistoryCopyPresentation(copy: copy), entry: entry)
        let titleHeight = Self.height(text.title, style: text.style, width: textWidth, limit: text.lines)
        let top = max(y, (bounds.height - titleHeight - 4 - Self.captionHeight) / 2)
        title.frame = NSRect(x: textX, y: text.overview == nil ? top : y, width: textWidth, height: titleHeight)
        var captionY = title.frame.maxY + 4
        if let files = text.overview {
            let height = Self.height(files, style: Controls.callout, width: textWidth, limit: 4)
            overview.frame = NSRect(x: textX, y: captionY, width: textWidth, height: height)
            captionY += height + 4
        }
        var x = textX
        for caption in captions {
            let width = max(0, min(caption.intrinsicContentSize.width, textX + textWidth - x))
            caption.frame = NSRect(x: x, y: captionY, width: width, height: Self.captionHeight)
            x += width + 6
        }
        if let application {
            if let applicationTooltipTag { application.removeToolTip(applicationTooltipTag) }
            applicationTooltipTag = application.addToolTip(application.bounds, owner: self, userData: nil)
        }
        openButton.frame = NSRect(x: bounds.width - buttonSize.width, y: (bounds.height - buttonSize.height) / 2, width: buttonSize.width, height: buttonSize.height)
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        applicationTooltip ?? ""
    }

    private func updateButton() {
        openButton.isHidden = !(hovering || selected) || !((copy.map(ClipboardHistoryDetail.opens)) ?? false)
    }

    private func caption(_ text: String) -> HostLabel { Controls.label(text, style: Controls.caption) }

    private static func rowText(_ presentation: ClipboardHistoryCopyPresentation, entry: ClipboardHistoryEntry)
        -> (title: String, style: HostTextStyle, lines: Int, overview: String?) {
        if presentation.fileCount > 1 {
            return (presentation.fileTitle, HostStyle.Settings.Font.cta, .max, presentation.fileOverview)
        }
        if entry.contentType == .image {
            return (presentation.title(for: entry), HostStyle.Settings.Font.cta, 2, nil)
        }
        return (presentation.title(for: entry), HostTextStyle(size: 14, weight: .medium), 2, nil)
    }

    static func height(for copy: ClipboardHistoryCopy, width: CGFloat, hasPreview: Bool) -> CGFloat {
        let presentation = ClipboardHistoryCopyPresentation(copy: copy)
        guard let entry = presentation.primary else { return 20 }
        let previewWidth = hasPreview ? ClipboardHistoryRowIconView.imageSize.width + 12 : 0
        let tileHeight: CGFloat = hasPreview ? ClipboardHistoryRowIconView.imageSize.height : 20
        let buttonWidth: CGFloat = ClipboardHistoryDetail.opens(copy)
            ? openButtonWidth(entry.contentType == .image ? localized("View") : localized("Edit")) + buttonGap
            : 0
        let textWidth = max(1, width - glyphLeading - 36 - previewWidth - buttonWidth)
        let text = rowText(presentation, entry: entry)
        let title = height(text.title, style: text.style, width: textWidth, limit: text.lines)
        let overview = text.overview.map { 4 + height($0, style: Controls.callout, width: textWidth, limit: 4) } ?? 0
        // An image row is 160 high around its 144 high picture.
        if hasPreview { return max(Self.imageRowHeight, 20 + title + overview + 4 + captionHeight) }
        return max(58, 20 + max(tileHeight, title + overview + 4 + captionHeight))
    }

    static let imageRowHeight: CGFloat = 160
    /// The cell starts at the row's 8 padding inside its highlight. The kind
    /// glyph (20) is centred in a 28 well, so it sits 4 in; the text starts
    /// 12 after the well, and Edit or View ends at the cell's edge, 12 after
    /// the text (Clipboard-History board).
    static let glyphLeading: CGFloat = (28 - 20) / 2
    static let buttonGap = HostStyle.Settings.Space.s3

    /// The table asks every row's height on each reload and resize: measure
    /// View and Edit once rather than building a button per row.
    private static var openButtonWidths: [String: CGFloat] = [:]

    private static func openButtonWidth(_ title: String) -> CGFloat {
        if let width = openButtonWidths[title] { return width }
        let width = ClipboardHistoryButton(title, small: true, action: {}).intrinsicContentSize.width
        openButtonWidths[title] = width
        return width
    }

    /// Measures a row's text as its labels draw it, for the table's row
    /// heights, which it asks before any cell exists.
    private static let measuring = HostLabel("", style: ClipboardHistoryControls.body)

    private static func height(_ text: String, style: HostTextStyle, width: CGFloat, limit: Int) -> CGFloat {
        measuring.style = style
        measuring.lineLimit = limit
        measuring.text = text
        return measuring.size(forWidth: max(1, width)).height
    }

    private static var captionHeight: CGFloat { height("·", style: Controls.caption, width: .infinity, limit: 1) }
}
