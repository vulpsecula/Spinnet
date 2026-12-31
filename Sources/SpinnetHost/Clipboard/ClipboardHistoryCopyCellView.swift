import AppKit
import SpinnetCore

final class ClipboardHistoryCopyCellView: NSTableCellView, NSViewToolTipOwner {
    private typealias Controls = ClipboardHistoryControls
    private let kindIcon = HostIconView(.type, size: 20, color: .secondaryLabelColor)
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
    private var hovering = false
    private var selected = false
    private var canOpen = false
    private var loadPreview: ((UUID) async -> NSImage?)?
    private var previewDidLoad: (() -> Void)?
    private lazy var openButton = ClipboardHistoryButton(small: true) {}
    private let pinButton = ClipboardHistoryButton(small: true, image: ClipboardHistoryCopyCellView.pinImage) {}

    override var isFlipped: Bool { true }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            openButton.cell?.backgroundStyle = .normal
            pinButton.cell?.backgroundStyle = .normal
        }
    }

    init() {
        super.init(frame: .zero)
        pinButton.isBordered = false
        pinButton.preferredSize = NSSize(width: Self.pinSide, height: Self.pinSide)
        for view in [kindIcon, tile, title, overview, openButton, pinButton] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit { previewTask?.cancel() }

    func configure(copy: ClipboardHistoryCopy, selected: Bool, minute: Date, open: (() -> Void)?, pin: @escaping () -> Void,
                   loadPreview: ((UUID) async -> NSImage?)?, previewDidLoad: @escaping () -> Void) {
        self.selected = selected
        canOpen = open != nil
        openButton.onPress = open ?? {}
        pinButton.onPress = pin
        let presentation = ClipboardHistoryCopyPresentation(copy: copy)
        guard let entry = presentation.primary else { return }
        let image = entry.contentType == .image
        tile.open = image ? open : nil
        updateAge(minute, copiedAt: entry.copiedAt)
        defer { updateButtons() }
        guard copy != self.copy else { return }
        previewTask?.cancel()
        previewTask = nil
        self.copy = copy
        pinButton.image = copy.isPinned ? Self.pinnedImage : Self.pinImage
        pinButton.contentTintColor = copy.isPinned ? .labelColor : .secondaryLabelColor
        pinButton.accessibleName = copy.isPinned ? localized("Unpin Item") : localized("Pin Item")
        pinButton.accessibleHelp = copy.isPinned
            ? localized("Unpin Item (⌘P). Items past the retention period expire immediately.")
            : localized("Pin Item (⌘P). Pinned items stay at the top and don’t expire.")
        pinButton.toolTip = pinButton.accessibleHelp
        self.loadPreview = image ? loadPreview : nil
        self.previewDidLoad = previewDidLoad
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
            captions += [Controls.label("\(preview.pixelWidth.formatted(number)) × \(preview.pixelHeight.formatted(number))",
                                                     style: HostTextStyle(size: 12, monospacedDigit: true))]
        }
        let app = caption(entry.sourceApplicationName)
        application = app
        applicationTooltip = entry.sourceBundleIdentifier
        applicationTooltipTag = nil
        captions += [app, age]
        for label in captions {
            label.setAccessibilityHelp(date)
            addSubview(label)
        }
        startPreviewIfNeeded()
        needsLayout = true
    }

    func updateSelection(_ selected: Bool) {
        self.selected = selected
        updateButtons()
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
        trackPointer()
        if window == nil {
            previewTask?.cancel()
            previewTask = nil
            hovering = false
            updateButtons()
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

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        updateButtons()
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        updateButtons()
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
        Controls.place(pinButton, x: bounds.width - Self.pinSide, centerY: bounds.midY)
        let openEdge = pinButton.frame.minX - Self.pinGap
        let textX = leading + 36 + (showsPreview ? tileSize.width + 12 : 0)
        let textWidth = max(0, openEdge - textX - (canOpen ? buttonSize.width + Self.buttonGap : 0))
        let text = Self.rowText(ClipboardHistoryCopyPresentation(copy: copy), entry: entry)
        let titleHeight = Self.height(text.title, style: text.style, width: textWidth, limit: text.lines)
        let lines = showsPreview ? imageCaptionLines(width: textWidth) : [captions]
        let top = max(y, (bounds.height - titleHeight - CGFloat(lines.count) * (4 + Self.captionHeight)) / 2)
        title.frame = NSRect(x: textX, y: text.overview == nil ? top : y, width: textWidth, height: titleHeight)
        var captionY = title.frame.maxY + 4
        if let files = text.overview {
            let height = Self.height(files, style: Controls.callout, width: textWidth, limit: 4)
            overview.frame = NSRect(x: textX, y: captionY, width: textWidth, height: height)
            captionY += height + 4
        }
        for line in lines {
            var x = textX
            for caption in line {
                let width = max(0, min(caption.intrinsicContentSize.width, textX + textWidth - x))
                caption.frame = NSRect(x: x, y: captionY, width: width, height: Self.captionHeight)
                x += width + Self.captionGap
            }
            captionY += Self.captionHeight + 4
        }
        if let application {
            if let applicationTooltipTag { application.removeToolTip(applicationTooltipTag) }
            applicationTooltipTag = application.addToolTip(application.bounds, owner: self, userData: nil)
        }
        Controls.place(openButton, x: openEdge - buttonSize.width, centerY: bounds.midY, size: buttonSize)
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        applicationTooltip ?? ""
    }

    private func imageCaptionLines(width: CGFloat) -> [[HostLabel]] {
        var lines: [[HostLabel]] = [[]]
        var x: CGFloat = 0
        for caption in captions {
            let size = caption.intrinsicContentSize.width
            let pair = caption === application ? Self.captionGap + age.intrinsicContentSize.width : 0
            if x > 0, x + size + pair > width {
                lines.append([])
                x = 0
            }
            lines[lines.count - 1].append(caption)
            x += size + Self.captionGap
        }
        return lines
    }

    private func updateButtons() {
        openButton.isHidden = !canOpen || !(hovering || selected)
        pinButton.isHidden = !(hovering || selected || copy?.isPinned == true)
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
        let textWidth = max(1, width - glyphLeading - 36 - previewWidth - buttonWidth - pinSide - pinGap)
        let text = rowText(presentation, entry: entry)
        let title = height(text.title, style: text.style, width: textWidth, limit: text.lines)
        let overview = text.overview.map { 4 + height($0, style: Controls.callout, width: textWidth, limit: 4) } ?? 0
        if hasPreview { return max(Self.imageRowHeight, 20 + title + overview + 4 + captionHeight) }
        return max(58, 20 + max(tileHeight, title + overview + 4 + captionHeight))
    }

    static let imageRowHeight: CGFloat = 160
    static let glyphLeading: CGFloat = (28 - 20) / 2
    static let buttonGap = HostStyle.Settings.Space.s3
    private static let pinSide: CGFloat = 28
    private static let pinGap = HostStyle.Settings.Space.s1
    private static let pinImage = LucideIcon.pin.image(size: 16)
    private static let pinnedImage = LucideIcon.pin.solid.image(size: 16)
    private static let captionGap = HostStyle.Settings.Space.s3

    /// The table asks every row's height on each reload and resize: measure
    /// View and Edit once rather than building a button per row.
    private static var openButtonWidths: [String: CGFloat] = [:]

    private static func openButtonWidth(_ title: String) -> CGFloat {
        if let width = openButtonWidths[title] { return width }
        let width = ClipboardHistoryButton(title, small: true, action: {}).intrinsicContentSize.width
        openButtonWidths[title] = width
        return width
    }

    private static let measuring = HostLabel("", style: ClipboardHistoryControls.body)
    private static let captionHeight = height("X", style: Controls.caption, width: .infinity, limit: 1)

    private static func height(_ text: String, style: HostTextStyle, width: CGFloat, limit: Int) -> CGFloat {
        measuring.style = style
        measuring.lineLimit = limit
        measuring.text = text
        // The shared measuring label must not retain a clipboard preview.
        defer { measuring.text = "" }
        return measuring.size(forWidth: max(1, width)).height
    }
}
