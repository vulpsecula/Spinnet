import AppKit

/// SwiftUI's SettingsStatusPill: a short state on a 20-point capsule, 8 in
/// from each end, in 11 pt semibold, in the original's colours: good, a
/// dark green (a light one in Dark) on green at 0.13; attention, a dark
/// orange (a light one in Dark) on orange at 0.13; neutral,
/// Chrome.secondary on Chrome.well(0.07). VoiceOver reads its text.
final class SettingsStatusPill: HostView {
    enum Tone { case neutral, good, attention }

    var text: String { didSet { label.text = text; updateSize() } }
    var tone: Tone { didSet { refreshLayerColors() } }

    private let label: HostLabel

    init(text: String, tone: Tone = .neutral) {
        self.text = text
        self.tone = tone
        label = HostLabel(text, style: HostTextStyle(size: 11, weight: .semibold))
        super.init()
        label.lineLimit = 1
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        addSubview(label)
        layer?.cornerRadius = 10
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: label.intrinsicContentSize.width + 16, height: 20)
    }

    override func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        updateSize()
    }

    override func layout() {
        super.layout()
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(x: 8, y: (bounds.height - height) / 2, width: max(0, bounds.width - 16), height: height)
    }

    override func updateLayerColors() {
        let foreground: NSColor
        let fill: NSColor
        switch tone {
        case .neutral:
            foreground = HostStyle.Chrome.secondary
            fill = HostStyle.Chrome.well(0.07)
        case .good:
            foreground = HostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A)
            fill = HostStyle.rgb(0x1E9E4A, alpha: 0.13)
        case .attention:
            foreground = HostStyle.dynamic(light: 0x9A4A00, dark: 0xFFB45C)
            fill = HostStyle.rgb(0xD96A00, alpha: 0.13)
        }
        label.textColor = foreground
        layer?.backgroundColor = fill.cgColor
    }

    private func updateSize() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}
