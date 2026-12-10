import Carbon

/// What the Open Menu panel's drawings play: the triggers as they are set.
/// The mouse presses the chosen button, holds it for the Hold time and, with
/// Click & Drag, moves to an item before letting go; the keyboard presses
/// the shortcut's own keys; the trackpad rests the chosen number of fingers
/// for the Rest time and, with Click & Drag, moves them.
struct OpenMenuGesture: Equatable {
    var mouseButton: Int
    var mouseClickDrag: Bool
    var mouseHold: TimeInterval
    /// The shortcut as key caps: modifiers in ⌃ ⌥ ⇧ ⌘ order, then the key.
    var shortcut: [String]
    /// The shortcut's key, for finding it on the drawn keyboard.
    var shortcutKeyCode: UInt16? = nil
    var keyboardHold: TimeInterval
    /// 0 when the trackpad does not open the Menu.
    var fingers: Int
    var trackpadClickDrag: Bool
    var trackpadRest: TimeInterval

    static func keys(of shortcut: MenuKeyboardShortcut) -> [String] {
        let modifiers: [(UInt32, String)] = [(UInt32(controlKey), "⌃"), (UInt32(optionKey), "⌥"),
                                             (UInt32(shiftKey), "⇧"), (UInt32(cmdKey), "⌘")]
        var keys = modifiers.filter { shortcut.modifiers & $0.0 != 0 }.map(\.1)
        var key = shortcut.displayValue
        for symbol in ["⌃", "⌥", "⇧", "⌘"] { key = key.replacingOccurrences(of: symbol, with: "") }
        key = key.trimmingCharacters(in: .whitespaces)
        if !key.isEmpty { keys.append(key.count > 1 ? key.lowercased() : key) }
        return keys
    }

    // MARK: Timing

    /// One loop of a drawing, in seconds: four, longer when the waiting
    /// time needs it.
    static func cycle(wait: TimeInterval) -> TimeInterval { max(4, 2.6 + wait + 1.4) }

    /// Where a loop stands for the mouse: when the button goes down, when
    /// the Menu opens, when the button comes up.
    struct MouseTimes { let press: Double, open: Double, release: Double, cycle: Double }
    var mouseTimes: MouseTimes {
        let cycle = Self.cycle(wait: mouseHold)
        let press = 0.92
        let open = press + 0.04 + mouseHold
        let release = mouseClickDrag ? max(open + 1.3, cycle * 0.78) : open + 0.3
        return MouseTimes(press: press, open: open, release: release, cycle: cycle)
    }

    struct KeyboardTimes { let firstPress: Double, open: Double, release: Double, cycle: Double }
    var keyboardTimes: KeyboardTimes {
        let cycle = Self.cycle(wait: keyboardHold)
        let lastPress = 0.6 + 0.3 * Double(max(shortcut.count - 1, 0))
        let open = lastPress + keyboardHold
        return KeyboardTimes(firstPress: 0.6, open: open, release: max(open + 0.5, cycle * 0.66), cycle: cycle)
    }

    struct TrackpadTimes { let rest: Double, open: Double, lift: Double, cycle: Double }
    var trackpadTimes: TrackpadTimes {
        let cycle = Self.cycle(wait: trackpadRest)
        let rest = 0.8
        let open = rest + trackpadRest
        return TrackpadTimes(rest: rest, open: open, lift: max(open + (trackpadClickDrag ? 1.2 : 0.6), cycle * 0.8), cycle: cycle)
    }
}
