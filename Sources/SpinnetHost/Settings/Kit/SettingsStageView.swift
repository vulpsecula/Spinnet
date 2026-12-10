import AppKit

/// SwiftUI's SettingsStage: the wallpaper every Settings page sits on. Not
/// soft: the flowing stage (FlowingStageLayerView, or the painted still
/// frame while FlowingStageLayerView.isFrozen or under Reduce Motion). Soft: the
/// painted still. Hidden from VoiceOver.
final class SettingsStageView: HostView {
    var soft: Bool { didSet { invalidateStage() } }

    private let flowing = FlowingStageLayerView()

    init(soft: Bool = false) {
        self.soft = soft
        super.init()
        setAccessibilityElement(false)
        addSubview(flowing)
        observeStageDisplayOptions()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let still = soft || FlowingStageLayerView.isStill
        flowing.isHidden = still
        if !still {
            flowing.frame = bounds
            flowing.stage = .init(size: bounds.size, dark: effectiveAppearance.isDark)
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard soft || FlowingStageLayerView.isStill else { return }
        drawSettingsStage(in: bounds, soft: soft)
    }

    override func updateLayerColors() { invalidateStage() }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        invalidateStage()
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        invalidateStage()
    }
}

extension HostView {
    /// Draws in the flipped view's top-left coordinate system.
    func drawSettingsStage(in rect: NSRect, soft: Bool, blur: CGFloat = 0, saturation: CGFloat = 1) {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard let image = SettingsStagePainter.image(size: rect.size, scale: scale, dark: effectiveAppearance.isDark,
                                                     soft: soft, blur: blur, saturation: saturation),
              let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(image, in: NSRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    func observeStageDisplayOptions() {
        NotificationCenter.default.addObserver(self, selector: #selector(stageDisplayOptionsDidChange(_:)),
                                               name: HostStyle.reduceMotionDidChange, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(stageDisplayOptionsDidChange(_:)),
                                                          name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                          object: nil)
    }

    @objc private func stageDisplayOptionsDidChange(_ notification: Notification) { invalidateStage() }

    func invalidateStage() {
        needsLayout = true
        needsDisplay = true
    }
}
