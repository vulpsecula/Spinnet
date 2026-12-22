import AppKit
import SpinnetCore

final class ClipboardHistoryRowIconView: HostView {
    /// An image row's picture box: the picture fits it whole, never cropped
    /// (Clipboard-History board).
    static let imageSize = NSSize(width: 216, height: 144)
    static let imageRadius: CGFloat = 10
    private static let symbolSize = NSSize(width: 26, height: 26)

    private let previewFrame = HostView()
    private let thumbnail = ClipboardHistoryDecorativeImage()
    private let icon = ClipboardHistoryDecorativeImage()
    private(set) var kindIcon = PhosphorIcon.textAa
    private var hasImage: Bool { thumbnail.image != nil }
    var open: (() -> Void)?

    override init() {
        super.init()
        layer?.cornerCurve = .continuous
        thumbnail.imageScaling = .scaleAxesIndependently
        previewFrame.layer?.masksToBounds = true
        previewFrame.layer?.cornerRadius = Self.imageRadius
        previewFrame.layer?.cornerCurve = .continuous
        previewFrame.layer?.borderWidth = HostStyle.Settings.hairline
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
        kindIcon = switch entry.contentType {
        case .text: .textAa
        case .richText: PhosphorIcon(codepoint: 0xE0A8)
        case .url: PhosphorIcon(codepoint: 0xE2E6)
        case .image: PhosphorIcon(codepoint: 0xE2CA)
        case .fileReference: PhosphorIcon(codepoint: 0xE710)
        case .binary: .briefcase
        }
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
        // Fit both axes together, then round each edge to the nearest pixel,
        // a half-pixel tie outwards, as SwiftUI does. NSImageView's
        // proportional mode rounds the size before centring.
        let fit = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let width = image.size.width * fit
        let height = image.size.height * fit
        let pixels = window?.backingScaleFactor ?? 1
        func edge(_ value: CGFloat, outward: FloatingPointRoundingRule) -> CGFloat {
            let scaled = value * pixels
            // At 2x SwiftUI sends a half-pixel edge outward; at 1x it rounds
            // as everywhere else.
            let tie = pixels > 1 && abs(scaled - scaled.rounded(.down) - 0.5) < 0.001
            return scaled.rounded(tie ? outward : .toNearestOrAwayFromZero) / pixels
        }
        let minX = edge((bounds.width - width) / 2, outward: .down)
        let minY = edge((bounds.height - height) / 2, outward: .down)
        let maxX = edge((bounds.width + width) / 2, outward: .up)
        let maxY = edge((bounds.height + height) / 2, outward: .up)
        thumbnail.frame = NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    override func updateLayerColors() {
        withoutLayerActions {
            layer?.cornerRadius = hasImage ? Self.imageRadius : 6
            layer?.backgroundColor = (hasImage ? HostStyle.Settings.cardFill : .clear).cgColor
            previewFrame.layer?.borderColor = HostStyle.Settings.cardLine.cgColor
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
