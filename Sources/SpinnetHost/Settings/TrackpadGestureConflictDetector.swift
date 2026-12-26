import Foundation

struct TrackpadGestureConflict: Identifiable, Equatable {
    let id: String
    let guidance: String
}

/// Three-finger drag is no conflict: the trigger keeps its clicks from the Menu
/// and follows the pointer it moves.
struct TrackpadGestureConflictDetector {
    static let lookUpOnThreeFingerTap = 2

    /// A saved trackpad setting by key: the largest value either trackpad
    /// keeps, so a gesture switched on for one of them counts.
    var setting: (String) -> Int? = Self.savedSetting

    func detect(_ configuration: MenuTriggerConfiguration) -> [TrackpadGestureConflict] {
        let drags = configuration.trackpadClickDragEnabled
        switch configuration.trackpadTrigger {
        case .off:
            return []
        case .threeFingers:
            var conflicts: [TrackpadGestureConflict] = []
            if setting("TrackpadThreeFingerTapGesture") == Self.lookUpOnThreeFingerTap { // Not localized: a file path or saved key
                conflicts.append(TrackpadGestureConflict(
                    id: "look-up", // Not localized: an internal identifier
                    guidance: localized("Look Up & data detectors also uses a three-finger tap. Set it to Force Click with one finger in System Settings → Trackpad, or choose Four Fingers.")
                ))
            }
            if drags, isOn("TrackpadThreeFingerHorizSwipeGesture") || isOn("TrackpadThreeFingerVertSwipeGesture") { // Not localized: a file path or saved key
                conflicts.append(TrackpadGestureConflict(
                    id: "three-finger-swipes", // Not localized: an internal identifier
                    guidance: localized("Three-finger swipes also switch pages, Spaces or Mission Control while you drag. Set them to four fingers in System Settings → Trackpad → More Gestures, or turn off Click & Drag.")
                ))
            }
            return conflicts
        case .fourFingers:
            guard drags, isOn("TrackpadFourFingerHorizSwipeGesture") || isOn("TrackpadFourFingerVertSwipeGesture") // Not localized: a file path or saved key
                    || isOn("TrackpadFourFingerPinchGesture") else { return [] } // Not localized: a file path or saved key
            return [TrackpadGestureConflict(
                id: "four-finger-swipes", // Not localized: an internal identifier
                guidance: localized("Four-finger swipes and pinches also switch Spaces, show Mission Control or open Launchpad while you drag. Turn them off in System Settings → Trackpad → More Gestures, or choose Three Fingers.")
            )]
        }
    }

    private func isOn(_ key: String) -> Bool {
        (setting(key) ?? 0) != 0
    }

    private static func savedSetting(_ key: String) -> Int? {
        [
            "com.apple.AppleMultitouchTrackpad", // Not localized: a file path or saved key
            "com.apple.driver.AppleBluetoothMultitouch.trackpad" // Not localized: a file path or saved key
        ].compactMap {
            (CFPreferencesCopyAppValue(key as CFString, $0 as CFString) as? NSNumber)?.intValue
        }.max()
    }
}
