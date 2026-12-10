import AppKit
import SpinnetCore

final class PluginPermissionsPageView: HostView {
    private let privacy: PrivacyPermissionsModel
    private let manifest: PluginManifest
    private let disclosure: PluginAccessDisclosureView
    private let content: PluginSheetContentView
    private let onDone: () -> Void
    private var escapeMonitor: Any?

    init(privacy: PrivacyPermissionsModel, manifest: PluginManifest, onDone: @escaping () -> Void) {
        self.privacy = privacy
        self.manifest = manifest
        self.onDone = onDone
        disclosure = PluginAccessDisclosureView(manifest: manifest, grants: privacy.capabilityGrants(for: manifest),
                                                consentedHTTPSHosts: privacy.consentedHTTPSHosts(for: manifest),
                                                setDecision: privacy.setCapabilityDecision)
        content = PluginSheetContentView(height: 640, header: [
            pluginSheetLabel(localized("Plugin Permissions"), .title),
            pluginSheetLabel(localized("Changes take effect immediately and apply to all Actions from this Plugin."),
                             .subheadline, color: .secondaryLabelColor)
        ], document: PluginSheetStack([disclosure], spacing: 0), footer: [
            PluginSheetRow([PluginSheetRow.spacer(), PluginSheetButton(localized("Done"), shortcut: .defaultAction, action: onDone)])
        ])
        super.init()
        frame.size = content.intrinsicContentSize
        addSubview(content)
        observe(privacy)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
    }

    override var intrinsicContentSize: NSSize { content.intrinsicContentSize }

    override func layout() {
        super.layout()
        content.frame = bounds
    }

    override func applyModelState() {
        disclosure.update(grants: privacy.capabilityGrants(for: manifest),
                          consentedHTTPSHosts: privacy.consentedHTTPSHosts(for: manifest))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
        guard window != nil else { return }
        // The sheet window handles Esc before dispatching it to its content.
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window, self.handleEscape(event) else { return event }
            return nil
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleEscape(event) || super.performKeyEquivalent(with: event)
    }

    private func handleEscape(_ event: NSEvent) -> Bool {
        guard !isHiddenOrHasHiddenAncestor, event.charactersIgnoringModifiers == "\u{1b}",
              event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
              (window?.firstResponder as? NSTextInputClient)?.hasMarkedText() != true else { return false }
        if !event.isARepeat { onDone() }
        return true
    }
}
