import AppKit

/// The Welcome Guide's Open the Menu step: the AppKit Open Menu panel on its
/// rounded card inside a vertical scroll view, with no pointer-leave closing.
final class WelcomeGuideTriggerView: HostView {
    let panel: OpenMenuPanelView
    private let scrollView = NSScrollView()
    private let document = HostView()
    private let card = WelcomeGuideTriggerCardView()
    private var cardCenterX: NSLayoutConstraint!

    init(trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel,
         onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?,
         openAccessibilitySettings: @escaping () -> Void) {
        panel = OpenMenuPanelView(trigger: trigger, privacy: privacy,
                                  onMouseCaptureChanged: onMouseCaptureChanged,
                                  openAccessibilitySettings: openAccessibilitySettings,
                                  onPointerLeft: nil, castsShadows: false)
        super.init()
        setAccessibilityElement(false)
        document.setAccessibilityElement(false)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.documentView = document
        addSubview(scrollView)
        installScroller()

        panel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            panel.topAnchor.constraint(equalTo: card.topAnchor),
            panel.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])

        card.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(card)
        cardCenterX = card.centerXAnchor.constraint(equalTo: document.centerXAnchor)
        NSLayoutConstraint.activate([
            cardCenterX,
            card.topAnchor.constraint(equalTo: document.topAnchor)
        ])

        card.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(cardFrameChanged),
                                               name: NSView.frameDidChangeNotification, object: card)
        NotificationCenter.default.addObserver(self, selector: #selector(installScroller),
                                               name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        observe(trigger)
        observe(privacy)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        needsLayout = true
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        sizeDocument()
    }

    @objc private func cardFrameChanged() { sizeDocument() }

    private func sizeDocument() {
        let viewportWidth = max(1, scrollView.contentView.frame.width)
        let cardHeight = panel.intrinsicContentSize.height
        let size = NSSize(width: viewportWidth, height: cardHeight)
        if document.frame.size != size { document.setFrameSize(size) }
    }

    @objc private func installScroller() {
        if !(scrollView.verticalScroller is HostScroller) { scrollView.verticalScroller = HostScroller() }
        if !scrollView.hasVerticalScroller { scrollView.hasVerticalScroller = true }
        if scrollView.hasHorizontalScroller { scrollView.hasHorizontalScroller = false }
        if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
        if !scrollView.autohidesScrollers { scrollView.autohidesScrollers = true }
    }
}

private final class WelcomeGuideTriggerCardView: HostView {
    private let background = CAShapeLayer()
    private let border = CAShapeLayer()

    override init() {
        super.init()
        setAccessibilityElement(false)
        layer?.masksToBounds = false
        border.fillColor = nil
        border.lineWidth = 0.5
        layer?.addSublayer(background)
        layer?.addSublayer(border)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        withoutLayerActions {
            background.frame = bounds
            background.path = StageGlassView.outline(in: bounds, radius: 20)
            border.frame = bounds
            border.path = StageGlassView.outline(in: bounds.insetBy(dx: 0.25, dy: 0.25), radius: 19.75)
        }
    }

    override func updateLayerColors() {
        withoutLayerActions {
            background.fillColor = HostStyle.Chrome.glass(1).cgColor
            border.strokeColor = HostStyle.Chrome.line(0.08).cgColor
        }
    }
}
