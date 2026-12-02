import AppKit
import Combine
import Foundation
import SpinnetCore

/// Owns the mouse, keyboard and trackpad triggers that open a Menu.
///
/// Mouse-input conflicts depend on the chosen button and its opening delay.
/// They refresh on every trigger edit and when Settings returns to the
/// foreground, where another app may have taken the button in the meantime.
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
    /// The trackpad fingers that open the Menu, off by default.
    @Published var trackpadTrigger: TrackpadTrigger {
        didSet { configurationDidChange() }
    }
    /// How long those fingers must rest before the Menu opens, shown on
    /// General. Edits are clamped to
    /// `MenuTriggerConfiguration.trackpadOpeningDelayRange`.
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
    /// System trackpad gestures that use the chosen trackpad tap.
    @Published private(set) var trackpadConflicts: [TrackpadGestureConflict]

    /// Spinnet's master switch. Off, the Host stops listening for the mouse
    /// button and keyboard shortcut, so both go back to other apps, and the
    /// Menu cannot open. The trigger itself is kept for switching back on.
    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Self.enabledKey)
            onEnabledChange?(isEnabled)
        }
    }

    static let enabledKey = "spinnet.enabled"

    /// Whether the user left Spinnet switched on, which it is until they don't.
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

    /// Re-runs detection without changing the trigger. The set of conflicting
    /// apps, and the system's trackpad gestures, can change while Settings
    /// sits open.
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
    /// Adapts callers that inject a button-only conflict check.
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
