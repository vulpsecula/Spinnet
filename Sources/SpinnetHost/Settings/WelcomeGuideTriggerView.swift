import AppKit

/// The Open the Menu step's column: what each trigger is for, and a line that
/// is ticked off when the user's own trigger opens the Menu.
final class WelcomeGuideTriggerColumnView: WelcomeGuideColumnView {
    private let practice: WelcomeGuidePracticeModel
    private let trigger: MenuTriggerModel
    private let privacy: PrivacyPermissionsModel
    private let row = WelcomeGuideRowView(.icon(.mouse), title: "")

    init(practice: WelcomeGuidePracticeModel, trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel) {
        self.practice = practice
        self.trigger = trigger
        self.privacy = privacy
        super.init()
        appendText(localized("Choose how you open the Menu. A side button on your mouse is quickest. Without one, record a keyboard shortcut or use the trackpad."))
        appendCard([row])
        updateTrigger()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateTrigger() {
        let opened = practice.done.contains(.openMenu)
        row.update(opened ? .done : .icon(.mouse),
                   title: opened ? localized("The Menu opened") : localized("Try it now"),
                   detail: trigger.openingInstruction(accessibilityGranted: privacy.accessibilityPermissionGranted))
    }
}

/// The Open the Menu step's stage: the Open Menu panel as Settings shows it,
/// centred, scrolling when its open column is taller than the stage.
final class WelcomeGuideTriggerView: HostView {
    private(set) var panel: OpenMenuPanelView!
    private let scrollView = HostScrollView()
    private let document = HostView()
    private let glass = StageGlassView(cornerRadius: HostStyle.Settings.Radius.x2l, veil: 0.86, blur: 30)

    init(trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel,
         onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?,
         openAccessibilitySettings: @escaping () -> Void) {
        super.init()
        // The keyboard column records whatever is pressed while it is open.
        // Away from the panel the user is trying the shortcut out.
        panel = OpenMenuPanelView(trigger: trigger, privacy: privacy, onMouseCaptureChanged: onMouseCaptureChanged,
                                  openAccessibilitySettings: openAccessibilitySettings,
                                  onPointerLeft: { [weak self] in self?.stopRecording() }, castsShadows: false)
        setAccessibilityElement(false)
        document.setAccessibilityElement(false)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.documentView = document
        scrollView.installHostScroller()
        addSubview(scrollView)
        document.addSubview(glass)
        document.addSubview(panel)
        panel.onHeightChange = { [weak self] in self?.needsLayout = true }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func stopRecording() {
        guard let focused = window?.firstResponder as? NSView, focused.isDescendant(of: panel) else { return }
        window?.makeFirstResponder(nil)
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        let size = panel.intrinsicContentSize
        let inset = HostStyle.Settings.Space.s4
        document.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, size.height + 2 * inset))
        panel.frame = NSRect(x: pixelRounded((document.frame.width - size.width) / 2),
                             y: pixelRounded((document.frame.height - size.height) / 2), width: size.width, height: size.height)
        glass.frame = panel.frame
    }
}
