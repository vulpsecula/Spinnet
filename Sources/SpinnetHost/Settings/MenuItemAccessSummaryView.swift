import AppKit
import SpinnetCore

final class MenuItemAccessSummaryView: PluginSheetStack {
    private let privacy: PrivacyPermissionsModel
    private let manifest: PluginManifest
    private weak var parentController: NSViewController?
    private var commandIDs: Set<CommandID>
    private var inputs: [CommandID: JSONValue]
    private var isExpanded = false
    private let disclosure: DisclosureHeader
    private let bodyStack = PluginSheetStack(spacing: 10, topInset: 8, fillsWidth: true)
    private let bodyContainer: IndentedBody
    private var permissionsPresenter: HostSheetPresenter?

    init(privacy: PrivacyPermissionsModel, manifest: PluginManifest, commandIDs: Set<CommandID>,
         inputs: [CommandID: JSONValue], isExpanded: Bool = false, parent: NSViewController? = nil) {
        self.privacy = privacy
        self.manifest = manifest
        self.commandIDs = commandIDs
        self.inputs = inputs
        self.isExpanded = isExpanded
        parentController = parent
        disclosure = DisclosureHeader(title: localized("Selected Commands — Access"), isExpanded: isExpanded) { _ in }
        bodyContainer = IndentedBody(body: bodyStack)
        super.init([disclosure, bodyContainer], spacing: 0, fillsWidth: true)
        disclosure.onToggle = { [weak self] expanded in
            self?.setExpanded(expanded)
        }
        observe(privacy)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(commandIDs: Set<CommandID>, inputs: [CommandID: JSONValue]) {
        guard self.commandIDs != commandIDs || self.inputs != inputs else { return }
        self.commandIDs = commandIDs
        self.inputs = inputs
        applyModelState()
    }

    func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        disclosure.isExpanded = expanded
        bodyContainer.isHidden = !expanded
        invalidateSheetLayout()
    }

    override func applyModelState() {
        bodyContainer.isHidden = !isExpanded
        var items: [NSView] = []

        for capability in capabilities {
            let isGranted = granted(capability)
            items.append(AccessSymbolLabel(
                "\(capability.localizedTitle): \(isGranted ? localized("Granted") : localized("Not granted"))",
                symbol: isGranted ? "checkmark.circle" : "lock"
            ))
        }
        for capability in optionalCapabilities {
            let isGranted = granted(capability)
            items.append(AccessSymbolLabel(
                isGranted ? localized("\(capability.localizedTitle) (Optional): Granted")
                    : localized("\(capability.localizedTitle) (Optional): Not granted"),
                symbol: isGranted ? "checkmark.circle" : "lock"
            ))
        }
        if capabilities.isEmpty && optionalCapabilities.isEmpty {
            items.append(HostLabel(localized("No Plugin access required for these Commands.")))
        }
        if needsScreenRecording {
            if privacy.screenRecordingAwaitsRestart {
                items.append(AccessSymbolLabel(privacy.statusTitle(for: .screenRecording),
                                               symbol: "arrow.clockwise"))
                let openTitle = localized("Open \(PluginSystemPermission.screenRecording.localizedTitle) Settings…")
                let openButton = PluginSheetButton(openTitle) { [weak self] in self?.openScreenRecordingSettings() }
                openButton.nameForAccessibility(openTitle.replacingOccurrences(of: "…", with: ""))
                items.append(openButton)
                if privacy.offersRestart(for: .screenRecording) {
                    items.append(RestartSpinnetLinkButton(action: privacy.restart))
                }
            } else {
                items.append(AccessSymbolLabel(localized("Screen Recording: Not granted"), symbol: "lock"))
                let enableButton = PluginSheetButton(localized("Enable Screen Recording…")) { [weak self] in
                    guard let self else { return }
                    if !self.privacy.requestScreenRecordingPermission() { self.openScreenRecordingSettings() }
                }
                enableButton.nameForAccessibility(localized("Enable Screen Recording"))
                items.append(enableButton)
            }
        }
        items.append(PluginSheetParagraph(
            localized("Permission changes apply immediately to all Actions from this Plugin. Your Menu Item edits are kept while you manage permissions."),
            typography: .caption
        ))
        let manageButton = PluginSheetButton(localized("Manage Permissions")) { [weak self] in
            self?.openPermissions()
        }
        manageButton.nameForAccessibility(localized("Manage Permissions for \(manifest.name)"))
        items.append(manageButton)

        bodyStack.replaceItems(items)
        invalidateSheetLayout()
    }

    private var capabilities: [PluginCapability] {
        manifest.capabilities.filter { capability in
            manifest.commands.contains { command in
                commandIDs.contains(command.id)
                    && manifest.requiredCapabilities(for: command, input: inputs[command.id]).contains(capability)
            }
        }
    }

    private var optionalCapabilities: [PluginCapability] {
        manifest.capabilities.filter { capability in
            manifest.commands.contains { command in
                commandIDs.contains(command.id)
                    && manifest.optionalCapabilities(forCommand: command).contains(capability)
            }
        }
    }

    private var needsScreenRecording: Bool {
        !privacy.screenRecordingPermissionGranted && manifest.commands.contains { command in
            commandIDs.contains(command.id)
                && manifest.requiredSystemPermissions(for: command, input: inputs[command.id]).contains(.screenRecording)
        }
    }

    private func granted(_ capability: PluginCapability) -> Bool {
        privacy.capabilityGrants(for: manifest).contains {
            $0.pluginID == manifest.id && $0.pluginVersion == manifest.version
                && $0.capability == capability && $0.decision == .granted
        }
    }

    private func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    private func openPermissions() {
        let host = parentController ?? window?.contentViewController
        guard let host, host.view.window != nil, permissionsPresenter == nil else { return }
        let presenter = HostSheetPresenter(onDidDismiss: { [weak self] in
            self?.permissionsPresenter = nil
        })
        permissionsPresenter = presenter
        presenter.update(isPresented: true, over: host) { [privacy, manifest, weak self] in
            let page = PluginPermissionsPageView(privacy: privacy, manifest: manifest) {
                self?.permissionsPresenter?.dismissFromSheet()
            }
            let scale = self?.hostEnvironment.textScale ?? 1
            page.updateHostEnvironment { $0.textScale = scale }
            let controller = NSViewController()
            controller.view = page
            controller.preferredContentSize = page.intrinsicContentSize
            return controller
        }
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let measured = super.size(forWidth: width)
        return NSSize(width: measured.width, height: pixelRounded(measured.height, .up))
    }

    private final class AccessSymbolLabel: HostView, PluginSheetMeasuring {
        private let label: HostLabel
        private let icon: NSImageView
        private let symbolName: String
        private var unroundedIconSize = NSSize.zero

        init(_ text: String, symbol: String) {
            symbolName = symbol
            label = HostLabel(text)
            icon = NSImageView(frame: .zero)
            super.init()
            icon.imageScaling = .scaleNone
            icon.contentTintColor = .labelColor
            icon.setAccessibilityElement(false)
            label.accessibilityKind = .hidden
            setAccessibilityElement(true)
            setAccessibilityRole(.staticText)
            setAccessibilityValue(text)
            setAccessibilityChildren([])
            addSubview(icon)
            addSubview(label)
            updateSymbol()
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func hostEnvironmentDidChange() {
            super.hostEnvironmentDidChange()
            updateSymbol()
        }

        private func updateSymbol() {
            let font = HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
            let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: font.pointSize, weight: .regular))
            icon.image = image
            unroundedIconSize = image.map { NSSize(width: $0.alignmentRect.width, height: $0.size.height) } ?? .zero
            invalidateIntrinsicContentSize()
            needsLayout = true
        }

        private var textX: CGFloat { pixelRounded(unroundedIconSize.width) + 8 }

        func size(forWidth width: CGFloat) -> NSSize {
            let text = label.size(forWidth: max(1, width - textX))
            // On a 1x screen SwiftUI's Label with the taller "lock" glyph
            // measures a fraction of a point taller than body text (rows
            // 26.1 pt apart), which the pixel grid rounds up; on a 2x screen
            // it is exactly as tall as the text (rows 26 pt apart).
            let lockExtra: CGFloat = symbolName == "lock" && pixelScale < 2 ? 0.5 : 0
            let symbolHeight = max(unroundedIconSize.height, text.height + lockExtra)
            return NSSize(width: textX + text.width, height: max(symbolHeight, text.height))
        }

        override func layout() {
            super.layout()
            let symbolWidth = pixelRounded(unroundedIconSize.width)
            let symbolHeight = pixelRounded(unroundedIconSize.height)
            let text = label.size(forWidth: max(1, bounds.width - textX))
            let iconY = pixelRounded((text.height - symbolHeight) / 2, .toNearestOrEven)
            icon.frame = NSRect(x: 0, y: iconY, width: symbolWidth, height: symbolHeight)
            label.frame = NSRect(x: textX, y: pixelRounded((bounds.height - text.height) / 2),
                                 width: text.width, height: text.height)
        }

        override func accessibilityFrame() -> NSRect {
            let start = pixelRounded(unroundedIconSize.width) >= 15 ? pixelRounded(1.5) : 1
            let rect = NSRect(x: start, y: 0, width: max(0, bounds.width - start), height: pixelRounded(bounds.height))
            return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
        }

        override func accessibilityChildren() -> [Any]? { [] }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            switch attribute {
            case .role: return NSAccessibility.Role.staticText.rawValue
            case .children: return []
            default: return super.accessibilityAttributeValue(attribute)
            }
        }
    }

    private final class IndentedBody: HostView, PluginSheetMeasuring {
        private let body: PluginSheetStack
        private let leadingIndent: CGFloat = 4

        init(body: PluginSheetStack) {
            self.body = body
            super.init()
            addSubview(body)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func size(forWidth width: CGFloat) -> NSSize {
            let content = body.size(forWidth: max(1, width - leadingIndent))
            return NSSize(width: min(width, leadingIndent + content.width), height: content.height)
        }

        override func layout() {
            super.layout()
            body.frame = NSRect(x: leadingIndent, y: 0, width: max(0, bounds.width - leadingIndent), height: bounds.height)
        }
    }

    private final class DisclosureHeader: HostView, PluginSheetMeasuring {
        /// The system's disclosure triangle, which SwiftUI's DisclosureGroup
        /// draws; it only shows the state (the header handles clicks and keys).
        private let chevron = DisclosureChevron()
        private let label: HostLabel
        private let titleText: String
        private let verticalPadding: CGFloat = 4
        /// SwiftUI starts the title 11.5 pt in, which the pixel grid makes 12 pt
        /// on a 1x screen and 11.5 pt on a 2x screen.
        private let textLeading: CGFloat = 11.5
        var onToggle: (Bool) -> Void

        var isExpanded: Bool {
            didSet {
                updateChevron()
                setAccessibilityValue(NSNumber(value: isExpanded ? 1 : 0))
            }
        }

        init(title: String, isExpanded: Bool, onToggle: @escaping (Bool) -> Void) {
            titleText = title
            self.isExpanded = isExpanded
            self.onToggle = onToggle
            label = HostLabel(title)
            super.init()
            chevron.setAccessibilityElement(false)
            label.accessibilityKind = .hidden
            addSubview(chevron)
            addSubview(label)
            setAccessibilityElement(true)
            setAccessibilityRole(.disclosureTriangle)
            setAccessibilityLabel(title)
            setAccessibilityValue(NSNumber(value: isExpanded ? 1 : 0))
            setAccessibilityChildren([])
            updateChevron()
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        private func updateChevron() {
            chevron.state = isExpanded ? .on : .off
            needsLayout = true
        }

        override var acceptsFirstResponder: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            toggle()
        }

        override func keyDown(with event: NSEvent) {
            if event.charactersIgnoringModifiers == " " {
                if !event.isARepeat { toggle() }
            } else {
                super.keyDown(with: event)
            }
        }

        private func toggle() {
            onToggle(!isExpanded)
        }

        func size(forWidth width: CGFloat) -> NSSize {
            let text = label.size(forWidth: max(1, width - textLeading))
            return NSSize(width: min(width, textLeading + text.width), height: text.height + 2 * verticalPadding)
        }

        override func layout() {
            super.layout()
            let text = label.size(forWidth: max(1, bounds.width - textLeading))
            label.frame = NSRect(x: pixelRounded(textLeading), y: verticalPadding, width: text.width, height: text.height)
            let iconSize = chevron.intrinsicContentSize
            let centerY = verticalPadding + text.height / 2
            chevron.frame = NSRect(
                x: pixelRounded((textLeading - iconSize.width) / 2 - DisclosureChevron.leadingShift),
                y: pixelRounded(centerY - iconSize.height / 2, .toNearestOrEven),
                width: iconSize.width, height: iconSize.height
            )
        }

        override func isAccessibilityEnabled() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .disclosureTriangle }
        override func accessibilityLabel() -> String? { titleText }
        override func accessibilityTitle() -> String? { nil }
        override func accessibilityValue() -> Any? { NSNumber(value: isExpanded ? 1 : 0) }
        override func accessibilityChildren() -> [Any]? { [] }
        override func accessibilityFrame() -> NSRect {
            let text = label.size(forWidth: max(1, bounds.width - textLeading))
            let rect = NSRect(x: -22, y: verticalPadding, width: text.width + 33.5, height: text.height)
            return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
        }
        override func accessibilityPerformPress() -> Bool {
            toggle()
            return true
        }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            switch attribute {
            case .role: return NSAccessibility.Role.disclosureTriangle.rawValue
            case .description: return titleText
            case .title: return nil
            case .value: return NSNumber(value: isExpanded ? 1 : 0)
            case .enabled: return NSNumber(value: true)
            case .children: return []
            default: return super.accessibilityAttributeValue(attribute)
            }
        }
    }
}

/// The system disclosure triangle, drawn as SwiftUI's DisclosureGroup draws
/// it; its header owns clicks, keys and accessibility.
private final class DisclosureChevron: NSButton {
    /// How far left of centring in the header's leading space SwiftUI puts it.
    static let leadingShift: CGFloat = 2.5

    init() {
        super.init(frame: .zero)
        setButtonType(.pushOnPushOff)
        bezelStyle = .disclosure
        title = ""
        refusesFirstResponder = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }
}
