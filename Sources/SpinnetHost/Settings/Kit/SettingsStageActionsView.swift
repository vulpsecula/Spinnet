import AppKit

final class SettingsStageActionsView: PluginLibraryLayout {
    let primary: PluginLibraryButton
    let undo: PluginLibraryButton
    let redo: PluginLibraryButton

    private let history = SettingsStageControlShape()
    private let divider = SettingsRowDividerView()

    init(label: String, title: String, content: NSView, iconOnly: Bool = false, action: @escaping () -> Void,
         undoLabel: String, redoLabel: String, undo: @escaping () -> Void, redo: @escaping () -> Void) {
        let primaryContent = SettingsStageControlContent(content, padding: iconOnly ? 0 : HostStyle.Settings.Space.s3,
                                                     fixedWidth: iconOnly ? HostStyle.Settings.Control.sm : nil)
        primary = PluginLibraryButton(title: title, content: primaryContent, feedback: .stage, action: action)
        self.undo = Self.historyButton(.undo2, half: .leadingHalf(HostStyle.Settings.Radius.lg), title: undoLabel, action: undo)
        self.redo = Self.historyButton(.redo2, half: .trailingHalf(HostStyle.Settings.Radius.lg), title: redoLabel, action: redo)
        super.init()
        group(label)
        [primary, history, self.undo, divider, self.redo].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(primaryEnabled: Bool = true, canUndo: Bool, canRedo: Bool) {
        primary.isEnabled = primaryEnabled
        primary.content.alphaValue = primaryEnabled ? 1 : HostStyle.Settings.disabledStageControlOpacity
        undo.isEnabled = canUndo
        undo.content.alphaValue = canUndo ? 1 : HostStyle.Settings.disabledStageControlOpacity
        redo.isEnabled = canRedo
        redo.content.alphaValue = canRedo ? 1 : HostStyle.Settings.disabledStageControlOpacity
    }

    private var historyWidth: CGFloat {
        2 * HostStyle.Settings.navigationButtonWidth + HostStyle.Settings.hairline
    }

    override func measure(width: CGFloat) -> NSSize {
        NSSize(width: primary.intrinsicContentSize.width + HostStyle.Settings.Space.s2 + historyWidth,
               height: HostStyle.Settings.Control.sm)
    }

    override func placeContent() {
        let height = HostStyle.Settings.Control.sm
        let half = HostStyle.Settings.navigationButtonWidth
        let line = HostStyle.Settings.hairline
        let primaryWidth = primary.intrinsicContentSize.width
        let x = primaryWidth + HostStyle.Settings.Space.s2
        primary.frame = NSRect(x: 0, y: 0, width: primaryWidth, height: height)
        history.frame = NSRect(x: x, y: 0, width: historyWidth, height: height)
        undo.frame = NSRect(x: x, y: 0, width: half, height: height)
        let dividerHeight = HostStyle.Settings.historyDividerHeight
        divider.frame = NSRect(x: x + half, y: (height - dividerHeight) / 2, width: line, height: dividerHeight)
        redo.frame = NSRect(x: divider.frame.maxX, y: 0, width: half, height: height)
    }

    private static func historyButton(_ glyph: LucideIcon, half: HostFeedbackStyle.Shape, title: String,
                                      action: @escaping () -> Void) -> PluginLibraryButton {
        let icon = PluginLibraryGlyphView(glyph, size: 14, color: HostStyle.Chrome.label)
        let content = PluginLibraryFixedFrame(icon, width: HostStyle.Settings.navigationButtonWidth,
                                             height: HostStyle.Settings.Control.sm)
        return PluginLibraryButton(title: title, content: content,
                                   feedback: .init(tint: .stage, shape: half, motion: .capsule), action: action)
    }
}

final class SettingsStageControlShape: HostView {
    override init() {
        super.init()
        setAccessibilityElement(false)
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = HostStyle.Settings.Radius.lg
        layer?.borderWidth = HostStyle.Settings.hairline
        observeDisplayOptionsForColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayerColors() {
        let dark = effectiveAppearance.isDark
        let veil = NSColor.white.withAlphaComponent(HostStyle.Settings.stageControlVeil(dark: dark))
        let edge = NSColor.white.withAlphaComponent(HostStyle.Settings.stageControlEdge(dark: dark))
        withoutLayerActions {
            layer?.backgroundColor = (HostStyle.reduceTransparency
                ? (dark ? HostStyle.opaqueDark : HostStyle.opaqueLight) : veil).cgColor
            layer?.borderColor = (HostStyle.increaseContrast ? HostStyle.Settings.cardLine : edge).cgColor
        }
    }
}

final class SettingsStageControlContent: PluginLibraryLayout, HostFeedbackSurface {
    private let shape = SettingsStageControlShape()
    private let content: NSView
    private let padding: CGFloat
    private let fixedWidth: CGFloat?

    init(_ content: NSView, padding: CGFloat, fixedWidth: CGFloat? = nil) {
        self.content = content
        self.padding = padding
        self.fixedWidth = fixedWidth
        super.init()
        addSubview(shape)
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func place(_ feedback: HostPointerFeedback) { addSubview(feedback, positioned: .above, relativeTo: shape) }

    override func measure(width: CGFloat) -> NSSize {
        NSSize(width: fixedWidth ?? content.librarySize(width: width).width + 2 * padding,
               height: HostStyle.Settings.Control.sm)
    }

    override func placeContent() {
        shape.frame = bounds
        let size = content.librarySize(width: max(0, bounds.width - 2 * padding))
        content.frame = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                               width: size.width, height: size.height)
    }

    override func updateLayerColors() {
        let opacity: Float = effectiveAppearance.isDark ? 0 : HostStyle.Settings.stageTextShadowOpacity
        Self.applyShadow(opacity, in: content)
    }

    private static func applyShadow(_ opacity: Float, in view: NSView) {
        if let label = view as? HostLabel {
            label.layer?.shadowColor = NSColor.white.cgColor
            label.layer?.shadowOpacity = opacity
            label.layer?.shadowRadius = HostStyle.Settings.stageTextShadowRadius
            label.layer?.shadowOffset = NSSize(width: 0, height: -HostStyle.Settings.stageTextShadowDrop)
        }
        for subview in view.subviews { applyShadow(opacity, in: subview) }
    }

    static func label(_ title: String, style: HostTextStyle) -> HostLabel {
        let label = HostLabel(title, style: style)
        label.lineLimit = 1
        label.accessibilityKind = .hidden
        label.layer?.shadowColor = NSColor.white.cgColor
        label.layer?.shadowOpacity = HostStyle.Settings.stageTextShadowOpacity
        label.layer?.shadowRadius = HostStyle.Settings.stageTextShadowRadius
        label.layer?.shadowOffset = NSSize(width: 0, height: -HostStyle.Settings.stageTextShadowDrop)
        return label
    }
}
