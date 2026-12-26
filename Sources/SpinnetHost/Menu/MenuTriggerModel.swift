import AppKit
import Combine
import Foundation
import SpinnetCore

final class MenuTriggerModel: ObservableObject {
    @Published var mouseButton: Int {
        didSet { configurationDidChange() }
    }
    @Published var mouseClickDragEnabled: Bool {
        didSet { configurationDidChange() }
    }
    @Published var trackpadClickDragEnabled: Bool {
        didSet { configurationDidChange() }
    }
    @Published var keyboardShortcut: MenuKeyboardShortcut? {
        didSet { configurationDidChange() }
    }
    @Published var alternateActionMode: AlternateActionMode {
        didSet { configurationDidChange() }
    }
    @Published var trackpadTrigger: TrackpadTrigger {
        didSet { configurationDidChange() }
    }
    @Published var trackpadOpeningDelay: TimeInterval {
        didSet {
            let bounded = MenuTriggerConfiguration.boundedTrackpadOpeningDelay(trackpadOpeningDelay)
            guard bounded == trackpadOpeningDelay else {
                trackpadOpeningDelay = bounded
                return
            }
            configurationDidChange()
        }
    }
    @Published var mouseOpeningDelay: TimeInterval {
        didSet {
            let bounded = MenuTriggerConfiguration.boundedOpeningDelay(mouseOpeningDelay)
            guard bounded == mouseOpeningDelay else {
                mouseOpeningDelay = bounded
                return
            }
            configurationDidChange()
        }
    }
    @Published var keyboardOpeningDelay: TimeInterval {
        didSet {
            let bounded = MenuTriggerConfiguration.boundedOpeningDelay(keyboardOpeningDelay)
            guard bounded == keyboardOpeningDelay else {
                keyboardOpeningDelay = bounded
                return
            }
            configurationDidChange()
        }
    }

    @Published private(set) var mouseInputConflicts: [MouseInputConflict]
    @Published private(set) var trackpadConflicts: [TrackpadGestureConflict]

    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Self.enabledKey)
            onEnabledChange?(isEnabled)
        }
    }

    static let enabledKey = "spinnet.enabled"

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    var onChange: ((MenuTriggerConfiguration) -> Void)?
    var onEnabledChange: ((Bool) -> Void)?

    var configuration: MenuTriggerConfiguration {
        MenuTriggerConfiguration(
            mouseButton: mouseButton,
            mouseClickDragEnabled: mouseClickDragEnabled,
            mouseOpeningDelay: mouseOpeningDelay,
            keyboardShortcut: keyboardShortcut,
            keyboardOpeningDelay: keyboardOpeningDelay,
            alternateActionMode: alternateActionMode,
            trackpadTrigger: trackpadTrigger,
            trackpadClickDragEnabled: trackpadClickDragEnabled,
            trackpadOpeningDelay: trackpadOpeningDelay
        )
    }

    private let defaults: UserDefaults
    private let conflictCheck: (Int, TimeInterval) -> [MouseInputConflict]
    private let trackpadConflictCheck: (MenuTriggerConfiguration) -> [TrackpadGestureConflict]

    init(
        defaults: UserDefaults = .standard,
        conflictCheck: @escaping (Int, TimeInterval) -> [MouseInputConflict] = { button, delay in
            MouseInputConflictDetector().detect(mouseButton: button, openingDelay: delay)
        },
        trackpadConflictCheck: @escaping (MenuTriggerConfiguration) -> [TrackpadGestureConflict] = {
            TrackpadGestureConflictDetector().detect($0)
        }
    ) {
        self.defaults = defaults
        self.conflictCheck = conflictCheck
        self.trackpadConflictCheck = trackpadConflictCheck
        let saved = MenuTriggerConfiguration(defaults: defaults)
        mouseButton = saved.mouseButton
        mouseClickDragEnabled = saved.mouseClickDragEnabled
        mouseOpeningDelay = saved.mouseOpeningDelay
        keyboardShortcut = saved.keyboardShortcut
        keyboardOpeningDelay = saved.keyboardOpeningDelay
        alternateActionMode = saved.alternateActionMode
        trackpadTrigger = saved.trackpadTrigger
        trackpadClickDragEnabled = saved.trackpadClickDragEnabled
        trackpadOpeningDelay = saved.trackpadOpeningDelay
        mouseInputConflicts = conflictCheck(saved.mouseButton, saved.mouseOpeningDelay)
        trackpadConflicts = trackpadConflictCheck(saved)
        isEnabled = Self.isEnabled(in: defaults)
    }

    func refreshConflicts() {
        // Settings refreshes on every App activation; an unchanged result
        // must not redraw the window while the system waits on Spinnet.
        let mouse = conflictCheck(mouseButton, mouseOpeningDelay)
        if mouse != mouseInputConflicts { mouseInputConflicts = mouse }
        let trackpad = trackpadConflictCheck(configuration)
        if trackpad != trackpadConflicts { trackpadConflicts = trackpad }
    }

    private func configurationDidChange() {
        let configuration = configuration
        configuration.save(to: defaults)
        onChange?(configuration)
        refreshConflicts()
    }
}

extension SettingsWindowModel {
    convenience init(
        editor: HostConfigurationEditor,
        metadata: ApplicationMetadata,
        capabilityGrantStore: PluginCapabilityGrantStore = PluginCapabilityGrantStore(),
        defaults: UserDefaults = .standard,
        clipboardHistoryStore: ClipboardHistoryStore? = nil,
        loginItem: LoginItemService = AppBundleLoginItemService(),
        interfaceLanguage: InterfaceLanguageModel? = nil,
        activation: ActivationModel? = nil,
        accessibilityPermissionCheck: @escaping () -> Bool = { AXIsProcessTrusted() },
        mouseInputConflictCheck: @escaping (Int) -> [MouseInputConflict],
        trackpadConflictCheck: @escaping (MenuTriggerConfiguration) -> [TrackpadGestureConflict] = {
            TrackpadGestureConflictDetector().detect($0)
        }
    ) {
        self.init(
            editor: editor, metadata: metadata, capabilityGrantStore: capabilityGrantStore,
            defaults: defaults, clipboardHistoryStore: clipboardHistoryStore, loginItem: loginItem,
            interfaceLanguage: interfaceLanguage, activation: activation,
            accessibilityPermissionCheck: accessibilityPermissionCheck,
            mouseInputConflictCheck: { button, _ in mouseInputConflictCheck(button) },
            trackpadConflictCheck: trackpadConflictCheck
        )
    }
}
