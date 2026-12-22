import AppKit

/// A short state (Liquid Glass Design Spec, "Status Pill"): a 6-point
/// semantic dot and the state in font.caption (11 pt medium, monospaced
/// digits), 4 apart, on a size.control.sm (28) rounded rectangle of
/// radius.sm with a quiet fill, 10 in from each end. Good is green,
/// attention orange, failed red, neutral the tertiary label colour. VoiceOver reads
/// its text.
final class SettingsStatusPill: HostView {
    enum Tone { case neutral, good, attention, failed, ongoing }

    var text: String { didSet { label.text = text; updateSize() } }
    var tone: Tone { didSet { refreshLayerColors() } }

    private let label: HostLabel
    private let dot = CALayer()
    private static let dotSize: CGFloat = 6
    private static let gap = HostStyle.Settings.glyphGap

    init(text: String, tone: Tone = .neutral) {
        self.text = text
        self.tone = tone
        label = HostLabel(text, style: HostStyle.Settings.Font.caption, color: HostStyle.Chrome.label)
        super.init()
        label.lineLimit = 1
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        addSubview(label)
        layer?.cornerRadius = HostStyle.Settings.Radius.sm
        layer?.cornerCurve = .continuous
        dot.cornerRadius = Self.dotSize / 2
        layer?.addSublayer(dot)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var padding: CGFloat { HostStyle.Settings.Space.s2_5 }

    override var intrinsicContentSize: NSSize {
        NSSize(width: padding + Self.dotSize + Self.gap + label.intrinsicContentSize.width + padding,
               height: HostStyle.Settings.Control.sm)
    }

    override func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        updateSize()
    }

    override func layout() {
        super.layout()
        let height = label.intrinsicContentSize.height
        let textX = padding + Self.dotSize + Self.gap
        label.frame = NSRect(x: textX, y: pixelRounded((bounds.height - height) / 2),
                             width: max(0, bounds.width - textX - padding), height: height)
        withoutLayerActions {
            dot.frame = NSRect(x: padding, y: pixelRounded((bounds.height - Self.dotSize) / 2),
                               width: Self.dotSize, height: Self.dotSize)
        }
    }

    override func updateLayerColors() {
        let tint: NSColor = switch tone {
        case .neutral: HostStyle.Chrome.tertiary
        case .good: .systemGreen
        case .attention: .systemOrange
        case .failed: .systemRed
        case .ongoing: .controlAccentColor
        }
        withoutLayerActions {
            dot.backgroundColor = tint.cgColor
            dot.shadowColor = tint.cgColor
            dot.shadowOffset = .zero
            dot.shadowRadius = 3
            dot.shadowOpacity = 0.65
            layer?.backgroundColor = HostStyle.Chrome.well(0.06).cgColor
        }
    }

    private func updateSize() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}
