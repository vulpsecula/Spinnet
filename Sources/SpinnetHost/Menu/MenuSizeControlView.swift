import AppKit

/// The native slider and the exact percentage field beside it.
final class MenuSizeControlView: HostView, NSTextFieldDelegate {
    private let appearanceModel: MenuAppearanceModel
    private let slider: MenuSizeSliderView
    private let titleLabel = HostLabel(localized("Menu Size"), style: HostStyle.Settings.Font.body)
    private let fieldWell = CALayer()
    private let field = MenuSizePercentageField()
    private let percent = HostLabel("%", style: HostTextStyle(size: 13), color: HostStyle.Chrome.secondary)
    private var isEditingInput = false
    private var isAdjustingSize = false

    init(appearance: MenuAppearanceModel) {
        appearanceModel = appearance
        slider = MenuSizeSliderView(
            value: MenuAppearanceConfiguration.menuSizePercentage(from: appearance.menuSize),
            range: MenuAppearanceConfiguration.menuSizeMinimumPercentage...MenuAppearanceConfiguration.menuSizeMaximumPercentage
        )
        super.init()
        fieldWell.cornerRadius = HostStyle.Settings.Radius.xs
        fieldWell.cornerCurve = .continuous
        layer?.addSublayer(fieldWell)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.alignment = .right
        field.textColor = .textColor
        field.placeholderString = "100"
        let fieldLabel = localized("Menu Size Percentage")
        field.setAccessibilityLabel(fieldLabel)
        field.cell?.setAccessibilityLabel(fieldLabel)
        field.setAccessibilityTitle(fieldLabel)
        field.cell?.setAccessibilityTitle(fieldLabel)
        field.delegate = self
        field.target = self
        field.action = #selector(commitInput)

        slider.onValueChanged = { [weak self] percentage in
            guard let self else { return }
            appearanceModel.dragMenuSize(to: MenuAppearanceConfiguration.interactiveMenuSizeValue(forPercentage: percentage))
            showSize()
        }
        slider.onEditingChanged = { [weak self] in self?.sliderEditingChanged($0) }
        [titleLabel, slider, field, percent].forEach(addSubview)
        refreshLayerColors()
        observe(appearance)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: HostStyle.Settings.sideColumnWidth,
               height: headingHeight + HostStyle.Settings.Space.s1 + sliderHeight)
    }

    private var headingHeight: CGFloat { max(HostStyle.Settings.Control.sm, field.intrinsicContentSize.height) }
    private var sliderHeight: CGFloat { MenuSizeSliderView.labelHeight * hostEnvironment.textScale + MenuSizeSliderView.sliderHeight }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
    }

    override func applyModelState() {
        let scale = hostEnvironment.textScale
        if slider.textScale != scale { slider.textScale = scale }
        let font = HostTextStyle(size: 13, monospacedDigit: true).nsFont(scale: scale)
        if field.font != font { field.font = font }
        showSize()
    }

    private func showSize() {
        slider.setValue(currentPercentage)
        if !isEditingInput, field.currentEditor() == nil { syncInput() }
    }

    override func updateLayerColors() {
        withoutLayerActions { fieldWell.backgroundColor = (isEditingInput ? HostStyle.Settings.fill : NSColor.clear).cgColor }
    }

    override func layout() {
        super.layout()
        let percentSize = percent.size(forWidth: 0)
        let right = bounds.width
        let fieldWidth = 52 * hostEnvironment.textScale
        let fieldX = right - percentSize.width - fieldWidth
        let fieldRect = NSRect(x: fieldX, y: 0, width: fieldWidth, height: headingHeight)
        let titleSize = titleLabel.size(forWidth: fieldX)
        titleLabel.frame = NSRect(x: 0, y: pixelRounded((headingHeight - titleSize.height) / 2),
                                 width: titleSize.width, height: titleSize.height)
        percent.frame = NSRect(x: right - percentSize.width, y: pixelRounded((headingHeight - percentSize.height) / 2),
                               width: percentSize.width, height: percentSize.height)
        let textHeight = field.intrinsicContentSize.height
        // The SwiftUI plain field centres fractional-size text on its baseline.
        let baselineOffset: CGFloat = hostEnvironment.textScale == 1 ? 0 : 0.5
        let textTop = pixelRounded((fieldRect.height - textHeight) / 2 + baselineOffset)
        field.frame = NSRect(x: fieldRect.minX, y: textTop, width: fieldRect.width, height: textHeight)
        field.wellFrame = fieldRect
        withoutLayerActions { fieldWell.frame = fieldRect }
        slider.frame = NSRect(x: 0, y: headingHeight + HostStyle.Settings.Space.s1, width: right, height: sliderHeight)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow != window, isAdjustingSize {
            isAdjustingSize = false
            slider.endTracking()
            appearanceModel.endMenuSizeAdjustment()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        isEditingInput = true
        refreshLayerColors()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        isEditingInput = false
        refreshLayerColors()
        commitInput()
    }

    private var currentPercentage: Double {
        MenuAppearanceConfiguration.menuSizePercentage(from: appearanceModel.draggedMenuSize ?? appearanceModel.menuSize)
    }

    private func sliderEditingChanged(_ editing: Bool) {
        guard isAdjustingSize != editing else { return }
        isAdjustingSize = editing
        if editing {
            appearanceModel.beginMenuSizeAdjustment()
        } else {
            let snapped = MenuAppearanceConfiguration.snappedMenuSizePercentage(currentPercentage)
            appearanceModel.dragMenuSize(to: MenuAppearanceConfiguration.menuSizeValue(forPercentage: snapped))
            appearanceModel.endMenuSizeAdjustment()
            showSize()
        }
    }

    private func syncInput() {
        let value = MenuAppearanceConfiguration.exactMenuSizeValue(forPercentage: currentPercentage)
        if field.stringValue != value { field.stringValue = value }
    }

    @objc private func commitInput() {
        let input = field.currentEditor()?.string ?? field.stringValue
        if let percentage = Double(input.trimmingCharacters(in: .whitespacesAndNewlines)), percentage.isFinite {
            let value = MenuAppearanceConfiguration.exactMenuSizeValue(forPercentage: percentage)
            if appearanceModel.menuSize != value { appearanceModel.menuSize = value }
        }
        syncInput()
        if let editor = field.currentEditor(), editor.string != field.stringValue {
            editor.string = field.stringValue
        }
    }
}

private final class MenuSizePercentageField: HostPlainTextField {
    var wellFrame: NSRect = .zero

    override func draw(_ dirtyRect: NSRect) {
        guard hostEnvironment.textScale != 1, let context = NSGraphicsContext.current?.cgContext else {
            super.draw(dirtyRect)
            return
        }
        // The SwiftUI field's fractional-size glyphs sit half a point inside
        // the native cell's trailing text inset. The hit target stays put.
        context.saveGState()
        context.translateBy(x: -0.5, y: 0)
        super.draw(dirtyRect)
        context.restoreGState()
    }

    override func accessibilityLabel() -> String? { localized("Menu Size Percentage") }

    override func accessibilityFrame() -> NSRect {
        guard let window, let superview else { return .zero }
        return window.convertToScreen(superview.convert(wellFrame, to: nil))
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .description { return accessibilityLabel() }
        return super.accessibilityAttributeValue(attribute)
    }
}
