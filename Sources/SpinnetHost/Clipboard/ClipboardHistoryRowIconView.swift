import AppKit
import SpinnetCore

final class ClipboardHistoryRowIconView: HostView {
    static let imageSize = NSSize(width: 200, height: 130)
    private static let symbolSize = NSSize(width: 26, height: 26)

    private let previewFrame = HostView()
    private let thumbnail = ClipboardHistoryDecorativeImage()
    private let icon = ClipboardHistoryDecorativeImage()
    private var hasImage: Bool { thumbnail.image != nil }
    var open: (() -> Void)?

    override init() {
        super.init()
        layer?.cornerCurve = .continuous
        thumbnail.imageScaling = .scaleAxesIndependently
        previewFrame.layer?.masksToBounds = true
        previewFrame.layer?.cornerRadius = 6
        previewFrame.layer?.cornerCurve = .continuous
        previewFrame.layer?.borderWidth = 1
        previewFrame.addSubview(thumbnail)
        icon.contentTintColor = .secondaryLabelColor
        addSubview(previewFrame)
        addSubview(icon)
        setAccessibilityRole(.image)
        setAccessibilityLabel(localized("Copied image preview"))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { hasImage ? Self.imageSize : Self.symbolSize }

    func show(_ entry: ClipboardHistoryEntry, multipleFiles: Bool) {
        let symbol: String
        switch entry.contentType {
        case .text: symbol = "text.alignleft"
        case .richText: symbol = "textformat"
        case .url: symbol = "link"
        case .image: symbol = "photo"
        case .fileReference: symbol = "doc"
        case .binary: symbol = "shippingbox"
        }
        icon.image = ClipboardHistoryControls.symbol(
            multipleFiles ? "doc.on.doc" : entry.fileReference?.previewIcon ?? symbol, size: 14)
        showPreview(multipleFiles ? nil : entry.imagePreview?.thumbnail.flatMap(NSImage.init(data:)))
    }

    func showPreview(_ image: NSImage?) {
        thumbnail.image = image
        icon.isHidden = image != nil
        previewFrame.isHidden = image == nil
        setAccessibilityElement(image != nil)
        invalidateIntrinsicContentSize()
        refreshLayerColors()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        icon.frame = bounds
        previewFrame.frame = bounds
        guard let image = thumbnail.image, image.size.width > 0, image.size.height > 0 else { return }
        // Fit both axes together, then align the edges to backing pixels.
        // NSImageView's proportional mode rounds the size before centring.
        let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        let frame = NSRect(x: (bounds.width - width) / 2, y: (bounds.height - height) / 2, width: width, height: height)
        thumbnail.frame = previewFrame.backingAlignedRect(frame, options: [
            .alignMinXNearest, .alignMinYNearest, .alignMaxXNearest, .alignMaxYNearest
        ])
    }

    override func updateLayerColors() {
        withoutLayerActions {
            layer?.cornerRadius = hasImage ? 8 : 6
            layer?.backgroundColor = HostStyle.faded(.quaternaryLabelColor, hasImage ? 0.35 : 0.5).cgColor
            previewFrame.layer?.borderColor = NSColor.quaternaryLabelColor.cgColor
        }
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return hasImage ? NSAccessibility.Role.image.rawValue : nil
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard hasImage, open != nil, frame.contains(point) else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        open?()
    }
}
