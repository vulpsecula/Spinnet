import AppKit

final class MouseButtonCaptureSession {
    private let captureHandler: (Int) -> Void

    init(capture: @escaping (Int) -> Void) {
        captureHandler = capture
    }

    func capture(_ buttonNumber: Int) {
        captureHandler(buttonNumber)
    }
}

final class MouseButtonCaptureView: NSView {
    var buttonNumber = MenuTriggerConfiguration.defaultMouseButton {
        didSet {
            setAccessibilityLabel(localized("Mouse trigger: \(MouseTriggerButton.displayName(for: buttonNumber))"))
            applyCompactState()
        }
    }
    var onChange: ((Int) -> Void)?
    var onRecordingChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    private(set) var isRecording = false
    var isCompact = false {
        didSet { applyCompactState() }
    }
    /// The compact recorder is a white raised button (the Triggers board:
    /// the Settings button glass, a 0.5 hairline and a 1-point shadow, 28
    /// high, radius 10, 12 side padding), drawn in layers below its title.
    private let compactChrome = NSView()
    private let compactLayer = SettingsCapsuleLayer()
    let compactLabel = HostLabel(style: HostStyle.Settings.Font.bodyStrong)

    func configure(buttonNumber: Int, compact: Bool, onChange: @escaping (Int) -> Void,
                   onRecordingChanged: @escaping (Bool, MouseButtonCaptureSession) -> Void) {
        isCompact = compact
        self.buttonNumber = buttonNumber
        self.onChange = onChange
        self.onRecordingChanged = onRecordingChanged
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { stopRecording() }
        super.viewWillMove(toWindow: newWindow)
    }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize {
        guard isCompact else { return NSSize(width: 250, height: 68) }
        // DESIGN.md: a control is 20, 28, 36 or 44 high.
        return NSSize(width: ceil(compactLabel.size(forWidth: .infinity).width) + 2 * HostStyle.Settings.Space.s3,
                      height: HostStyle.Settings.Control.sm)
    }

    private var compactText: String {
        isRecording ? localized("Press a mouse button…") : MouseTriggerButton.displayName(for: buttonNumber)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        compactChrome.wantsLayer = true
        compactChrome.layer?.masksToBounds = false
        compactLayer.shapeRadius = HostStyle.Settings.Radius.sm
        compactChrome.layer?.addSublayer(compactLayer)
        compactLabel.lineLimit = 1
        compactLabel.accessibilityKind = .hidden
        addSubview(compactChrome)
        addSubview(compactLabel)
        applyCompactState()
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp(localized("Click, then press a middle or additional mouse button to use as the Menu trigger."))
    }

    required init?(coder: NSCoder) {
        fatalError("MouseButtonCaptureView is not decoded from a nib")
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        setRecording(true)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard isRecording else { return }
        capture(event.buttonNumber)
    }

    private func capture(_ capturedButtonNumber: Int) {
        guard isRecording else { return }
        guard MouseTriggerButton.isSupported(capturedButtonNumber) else {
            NSSound.beep()
            return
        }
        buttonNumber = capturedButtonNumber
        setRecording(false)
        onChange?(capturedButtonNumber)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            stopRecording()
        } else {
            super.keyDown(with: event)
        }
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    func stopRecording() {
        setRecording(false)
    }

    private func setRecording(_ recording: Bool) {
        guard recording != isRecording else { return }
        isRecording = recording
        let session = MouseButtonCaptureSession { [weak self] buttonNumber in
            self?.capture(buttonNumber)
        }
        onRecordingChanged?(recording, session)
        applyCompactState()
    }

    private func applyCompactState() {
        compactChrome.isHidden = !isCompact
        compactLabel.isHidden = !isCompact
        compactLabel.text = compactText
        compactLabel.textColor = isRecording ? .controlAccentColor : HostStyle.Chrome.label
        updateCompactChrome()
        invalidateIntrinsicContentSize()
        needsLayout = true
        needsDisplay = true
    }

    private func updateCompactChrome() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                if isRecording {
                    compactLayer.setFill(NSColor.controlAccentColor.withAlphaComponent(0.12))
                    compactLayer.setBorder(.controlAccentColor, width: 1.5)
                    compactLayer.setShadow(.clear, radius: 0, down: 0, opacity: 0)
                } else {
                    let colors = HostStyle.Settings.buttonGlass
                    compactLayer.setFill(colors.0, colors.1)
                    compactLayer.setBorder(HostStyle.Settings.cardLine, width: HostStyle.Settings.hairline)
                    compactLayer.setShadow(HostStyle.faded(HostStyle.Chrome.shadow, 0.08), radius: 2, down: 1)
                }
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateCompactChrome()
    }

    override func layout() {
        super.layout()
        compactChrome.frame = bounds
        withoutLayerActions { compactLayer.resize(to: compactChrome.bounds) }
        let size = compactLabel.size(forWidth: max(0, bounds.width - 2 * HostStyle.Settings.Space.s3))
        compactLabel.frame = NSRect(x: pixelRounded((bounds.width - size.width) / 2),
                                    y: pixelRounded((bounds.height - size.height) / 2),
                                    width: size.width, height: size.height)
    }

    /// The title and chrome are parts of the one button.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(point) else { return nil }
        return self
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !isCompact else { return }
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        NSColor.controlBackgroundColor.setFill()
        card.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        card.lineWidth = isRecording ? 2 : 1
        card.stroke()

        drawMouse(in: NSRect(x: 12, y: 7, width: 42, height: 54))

        let title = MouseTriggerButton.displayName(for: buttonNumber) as NSString
        title.draw(
            at: NSPoint(x: 70, y: 34),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.labelColor
            ]
        )
        let instruction = (isRecording ? localized("Press a mouse button…") : localized("Click to change")) as NSString
        instruction.draw(
            at: NSPoint(x: 70, y: 14),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: isRecording ? NSColor.controlAccentColor : NSColor.secondaryLabelColor
            ]
        )
    }

    private func drawMouse(in rect: NSRect) {
        let outline = NSBezierPath(roundedRect: rect, xRadius: 18, yRadius: 18)
        NSColor.separatorColor.withAlphaComponent(0.25).setFill()
        outline.fill()
        NSColor.secondaryLabelColor.setStroke()
        outline.lineWidth = 1.5
        outline.stroke()

        let wheel = NSBezierPath(roundedRect: NSRect(x: rect.midX - 3, y: rect.maxY - 20, width: 6, height: 13), xRadius: 3, yRadius: 3)
        (buttonNumber == 2 ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).setFill()
        wheel.fill()

        for (index, yOffset) in [3, 4].enumerated() {
            let side = NSBezierPath(roundedRect: NSRect(x: rect.minX - 3, y: rect.minY + 15 + CGFloat(index * 13), width: 10, height: 8), xRadius: 3, yRadius: 3)
            (buttonNumber == yOffset ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).setFill()
            side.fill()
        }

        if buttonNumber > 4 {
            let badge = "\(buttonNumber + 1)" as NSString
            badge.draw(
                at: NSPoint(x: rect.midX - 4, y: rect.midY - 7),
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 10, weight: .bold),
                    .foregroundColor: NSColor.controlAccentColor
                ]
            )
        }
    }
}
