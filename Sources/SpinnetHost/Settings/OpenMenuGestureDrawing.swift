import Carbon
import SwiftUI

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

/// A flat drawing of each trigger, as the Open Menu board draws it: an
/// outlined device on a grey well, indigo circles for fingers that leave a
/// short fading trail when they move, a ring that fills while the trigger
/// is held and a pulse when the Menu would open. Under Reduce Motion
/// nothing moves.
struct OpenMenuGestureDrawing: View {
    let kind: OpenMenuPanel.Column
    let gesture: OpenMenuGesture
    let isOpen: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Palette.openWell)
            if isOpen {
                if HostStyle.reduceMotion {
                    open(time: stillTime)
                } else {
                    TimelineView(.animation) { context in
                        open(time: context.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }

    /// The moment a still drawing shows: pressed, the Menu just opened.
    private var stillTime: TimeInterval {
        switch kind {
        case .mouse: return gesture.mouseTimes.open + 0.05
        case .keyboard: return gesture.keyboardTimes.open + 0.05
        case .trackpad: return gesture.trackpadTimes.open + 0.05
        }
    }

    enum Palette {
        static let openWell = SwiftUIHostStyle.dynamic(light: 0xF3F4F7, dark: 0x26282F)
        static let closedWell = SwiftUIHostStyle.dynamic(light: 0xECEEF2, dark: 0x23252B)
        static let device = SwiftUIHostStyle.dynamic(light: 0xFBFBFD, dark: 0x33353D)
        static let outline = SwiftUIHostStyle.dynamic(light: 0xB6B8BF, dark: 0x6B6F7A)
        static let sideButton = SwiftUIHostStyle.dynamic(light: 0xD6D8DE, dark: 0x4A4D56)
        static let finger = Color(red: 0x7B / 255, green: 0x88 / 255, blue: 0xDA / 255)
        static let lit = Color(red: 0x7A / 255, green: 0x88 / 255, blue: 0xDC / 255)
        static let keyLit = SwiftUIHostStyle.dynamic(light: 0xE6E9FB, dark: 0x3B3F63)
        static let keyGlyph = SwiftUIHostStyle.dynamic(light: 0x5463C8, dark: 0xAAB3FF)
        static let keyIdle = SwiftUIHostStyle.dynamic(light: 0x9A9DA8, dark: 0x8A8E99)
    }

    // MARK: Open drawings (272 × 112)

    private func open(time: TimeInterval) -> some View {
        Canvas { context, size in
            // The board's drawings are 272 × 112: scaled to fit the well and
            // centred, so nothing in them leaves it.
            let scale = min(size.width / 272, size.height / 112)
            context.translateBy(x: (size.width - 272 * scale) / 2, y: (size.height - 112 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            switch kind {
            case .mouse: drawMouse(&context, time: time)
            case .keyboard: drawKeyboard(&context, time: time)
            case .trackpad: drawTrackpad(&context, time: time)
            }
        }
    }

    /// Easing for the board's `cubic-bezier(.4, 0, .2, 1)`.
    private static func ease(_ t: Double) -> Double {
        let x = min(max(t, 0), 1)
        return x * x * (3 - 2 * x)
    }

    private static func progress(_ time: Double, from start: Double, to end: Double) -> Double {
        ease((time - start) / max(end - start, 0.0001))
    }

    private static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// The pulse of the Menu opening: a ring that grows and fades.
    private static func drawPulse(_ context: inout GraphicsContext, at center: CGPoint, diameter: CGFloat, since: Double) {
        guard since >= 0, since < 0.56 else { return }
        let opacity = since < 0.06 ? 0.9 * since / 0.06 : 0.9 * (1 - progress(since, from: 0.06, to: 0.56))
        let scale = since < 0.06 ? 0.75 : 0.75 + 0.65 * progress(since, from: 0.06, to: 0.56)
        let radius = diameter / 2 * scale
        context.stroke(circle(center, radius), with: .color(Palette.lit.opacity(0.75 * opacity / 0.9)), lineWidth: 2)
    }

    /// Where the chosen mouse button is on the drawing, and where the finger
    /// rests on it.
    private func mouseButtonRect(_ button: Int) -> (rect: CGRect, finger: CGPoint, radius: CGFloat) {
        switch button {
        case 2: return (CGRect(x: 143, y: 21, width: 8, height: 15), CGPoint(x: 147, y: 26), 4)
        case 3: return (CGRect(x: 112, y: 60, width: 8, height: 16), CGPoint(x: 100, y: 68), 4)
        default: return (CGRect(x: 112, y: 40, width: 8, height: 16), CGPoint(x: 100, y: 48), 4)
        }
    }

    private func drawMouse(_ context: inout GraphicsContext, time: TimeInterval) {
        let times = gesture.mouseTimes
        let t = time.truncatingRemainder(dividingBy: times.cycle)
        let button = mouseButtonRect(gesture.mouseButton)

        // The whole mouse moves with Click & Drag, and back after.
        func offset(at t: Double) -> CGSize {
            guard gesture.mouseClickDrag else { return .zero }
            let out = Self.progress(t, from: times.open + 0.3, to: times.open + 0.7)
            let back = Self.progress(t, from: times.release + 0.4, to: times.cycle)
            let amount = out * (1 - back)
            // The body spans y 8.5–103.5 of 112 with its outline, so it
            // travels mostly sideways and stays inside the well.
            return CGSize(width: 34 * amount, height: -6 * amount)
        }
        /// The finger: arriving from the left, pressing, lifting away.
        func finger(at t: Double) -> (center: CGPoint, scale: CGFloat, opacity: Double) {
            let base = button.finger
            if t < times.press - 0.6 { return (base, 1.15, 0) }
            if t < times.press - 0.2 {
                let p = Self.progress(t, from: times.press - 0.6, to: times.press - 0.2)
                return (CGPoint(x: base.x - 16 + 13 * p, y: base.y), 1.15 - 0.09 * p, p)
            }
            if t < times.press {
                let p = Self.progress(t, from: times.press - 0.2, to: times.press)
                return (CGPoint(x: base.x - 3 + 3 * p, y: base.y), 1.06 - 0.12 * p, 1)
            }
            if t < times.release { return (base, 0.94, 1) }
            let p = Self.progress(t, from: times.release, to: times.release + 0.32)
            let gone = Self.progress(t, from: times.release + 0.32, to: times.release + 0.56)
            return (CGPoint(x: base.x - 14 * p - 2 * gone, y: base.y), 0.94 + 0.18 * p, (1 - 0.2 * p) * (1 - gone))
        }

        // A short trail behind the finger while it moves.
        for (lag, alpha) in [(0.2, 0.06), (0.15, 0.14), (0.1, 0.26), (0.05, 0.42)] {
            let past = t - lag
            guard past > 0 else { continue }
            let state = finger(at: past)
            let shift = offset(at: past)
            var ghost = context
            ghost.translateBy(x: shift.width, y: shift.height)
            ghost.fill(Self.circle(state.center, 10 * state.scale), with: .color(Palette.finger.opacity(alpha * state.opacity)))
        }

        let shift = offset(at: t)
        var device = context
        device.translateBy(x: shift.width, y: shift.height)
        let body = Path(roundedRect: CGRect(x: 118, y: 10, width: 58, height: 92), cornerRadius: 29)
        device.fill(body, with: .color(Palette.device))
        device.stroke(body, with: .color(Palette.outline), lineWidth: 3)
        var split = Path(); split.move(to: CGPoint(x: 147, y: 10)); split.addLine(to: CGPoint(x: 147, y: 41))
        device.stroke(split, with: .color(Palette.outline), lineWidth: 3)
        let wheel = Path(roundedRect: CGRect(x: 143, y: 21, width: 8, height: 15), cornerRadius: 4)
        device.fill(wheel, with: .color(Palette.device))
        device.stroke(wheel, with: .color(Palette.outline), lineWidth: 2)
        for y in [40.0, 60.0] {
            device.fill(Path(roundedRect: CGRect(x: 112, y: y, width: 8, height: 16), cornerRadius: 4),
                        with: .color(Palette.sideButton))
        }
        if gesture.mouseButton > 4 {
            device.draw(Text("\(gesture.mouseButton + 1)").font(.system(size: 13, weight: .bold)).foregroundColor(Palette.lit),
                        at: CGPoint(x: 147, y: 70))
        }
        // The button lights while it is held down.
        let lit = t >= times.press + 0.04 && t < times.release
        if lit {
            device.fill(Path(roundedRect: button.rect, cornerRadius: button.radius), with: .color(Palette.lit))
        }
        let state = finger(at: t)
        device.fill(Self.circle(state.center, 10 * state.scale), with: .color(Palette.finger.opacity(state.opacity)))
        // The ring fills over the Hold time.
        if gesture.mouseHold > 0, t >= times.press + 0.04, t < times.open + 0.32 {
            let fill = min(1, (t - times.press - 0.04) / gesture.mouseHold)
            let fade = t > times.open ? 1 - Self.progress(t, from: times.open, to: times.open + 0.32) : 1
            var ring = Path()
            ring.addArc(center: state.center, radius: 15, startAngle: .degrees(-90),
                        endAngle: .degrees(-90 + 360 * fill), clockwise: false)
            device.stroke(ring, with: .color(Palette.lit.opacity(fade)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        Self.drawPulse(&device, at: button.finger, diameter: 64, since: t - times.open)
    }

    /// A Mac keyboard as the keyboard drawing shows it: six rows of keys in
    /// key-width units (15 to a row), each with its key code, or a modifier.
    private struct Key {
        let width: CGFloat
        var code: Int?
        var modifier: String?
    }

    private static let keyboardRows: [[Key]] = {
        func k(_ code: Int, _ width: CGFloat = 1) -> Key { Key(width: width, code: code) }
        func m(_ symbol: String, _ width: CGFloat) -> Key { Key(width: width, modifier: symbol) }
        let blank = { (width: CGFloat) in Key(width: width) }
        return [
            [k(kVK_Escape, 1.5)] + [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                    kVK_F11, kVK_F12].map { k($0, 1.125) },
            [kVK_ANSI_Grave, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7,
             kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0, kVK_ANSI_Minus, kVK_ANSI_Equal].map { k($0) } + [k(kVK_Delete, 2)],
            [k(kVK_Tab, 1.5)] + [kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_E, kVK_ANSI_R, kVK_ANSI_T, kVK_ANSI_Y, kVK_ANSI_U,
                                 kVK_ANSI_I, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket].map { k($0) }
                + [k(kVK_ANSI_Backslash, 1.5)],
            [blank(1.75)] + [kVK_ANSI_A, kVK_ANSI_S, kVK_ANSI_D, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_J,
                             kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_Semicolon, kVK_ANSI_Quote].map { k($0) } + [k(kVK_Return, 2.25)],
            [m("⇧", 2.25)] + [kVK_ANSI_Z, kVK_ANSI_X, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_B, kVK_ANSI_N, kVK_ANSI_M,
                              kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash].map { k($0) } + [blank(2.75)],
            [blank(1), m("⌃", 1), m("⌥", 1), m("⌘", 1.25), k(kVK_Space, 5.5), blank(1.25), blank(1),
             k(kVK_LeftArrow, 1), k(kVK_UpArrow, 1), k(kVK_RightArrow, 1)]
        ]
    }()

    /// Each key's rectangle on the 272 × 112 drawing.
    private static let keyboardFrames: [(key: Key, rect: CGRect)] = {
        let origin = CGPoint(x: 8, y: 8), width: CGFloat = 256, height: CGFloat = 96, gap: CGFloat = 2
        let unit = width / 15
        let heights: [CGFloat] = [0.6, 1, 1, 1, 1, 1]
        let rowUnit = height / heights.reduce(0, +)
        var frames: [(Key, CGRect)] = []
        var y = origin.y
        for (row, keys) in keyboardRows.enumerated() {
            var x = origin.x
            let h = heights[row] * rowUnit
            for key in keys {
                frames.append((key, CGRect(x: x + gap / 2, y: y + gap / 2, width: key.width * unit - gap, height: h - gap)))
                x += key.width * unit
            }
            y += h
        }
        return frames
    }()

    private func drawKeyboard(_ context: inout GraphicsContext, time: TimeInterval) {
        let times = gesture.keyboardTimes
        let t = time.truncatingRemainder(dividingBy: times.cycle)
        // The keys of the shortcut, in the order they are pressed.
        var pressed: [(rect: CGRect, label: String)] = []
        for symbol in gesture.shortcut.dropLast() {
            if let frame = Self.keyboardFrames.first(where: { $0.key.modifier == symbol }) {
                pressed.append((frame.rect, symbol))
            }
        }
        if let code = gesture.shortcutKeyCode, let frame = Self.keyboardFrames.first(where: { $0.key.code == Int(code) }) {
            pressed.append((frame.rect, gesture.shortcut.last ?? ""))
        }
        for frame in Self.keyboardFrames {
            let cap = Path(roundedRect: frame.rect, cornerRadius: 2.5)
            context.fill(cap, with: .color(Palette.device))
            context.stroke(cap, with: .color(Palette.outline.opacity(0.8)), lineWidth: 1)
        }
        guard !pressed.isEmpty else { return }
        for (index, key) in pressed.enumerated() {
            let press = times.firstPress + 0.3 * Double(index)
            let release = times.release + 0.3 * Double(index)
            let down = t >= press && t < release
            // The cap lights while pressed and names itself.
            let cap = Path(roundedRect: key.rect, cornerRadius: 2.5)
            context.fill(cap, with: .color(down ? Palette.keyLit : Palette.keyLit.opacity(0.45)))
            context.stroke(cap, with: .color(Palette.lit.opacity(down ? 1 : 0.5)), lineWidth: 1)
            let size: CGFloat = key.label.count > 1 ? 7 : 9
            context.draw(Text(key.label).font(.system(size: size, weight: .semibold)).foregroundColor(Palette.keyGlyph),
                         at: CGPoint(x: key.rect.midX, y: key.rect.midY), anchor: .center)
            // A fingertip lands on the cap, then lifts.
            var opacity = 0.0, lift: CGFloat = 1
            if t >= press - 0.24, t < press {
                let p = Self.progress(t, from: press - 0.24, to: press)
                opacity = 0.85 + 0.15 * p; lift = 1 - p
            } else if down {
                opacity = 1; lift = 0
            } else if t >= release, t < release + 0.56 {
                let p = Self.progress(t, from: release, to: release + 0.32)
                let gone = Self.progress(t, from: release + 0.32, to: release + 0.56)
                opacity = (1 - 0.2 * p) * (1 - gone); lift = p
            }
            if opacity > 0 {
                context.fill(Self.circle(CGPoint(x: key.rect.midX, y: key.rect.midY - 6 * lift), 5.5 * (1 + 0.2 * lift)),
                             with: .color(Palette.finger.opacity(0.85 * opacity)))
            }
        }
        if let last = pressed.last {
            Self.drawPulse(&context, at: CGPoint(x: last.rect.midX, y: last.rect.midY), diameter: 40, since: t - times.open)
        }
    }

    /// Finger centres on the trackpad drawing: an arc, the middle ones higher.
    private static func fingerCentres(_ count: Int, center: CGPoint, spacing: CGFloat, rise: CGFloat) -> [CGPoint] {
        (0..<count).map { index in
            let offset = CGFloat(index) - CGFloat(count - 1) / 2
            let isEdge = index == 0 || index == count - 1
            return CGPoint(x: center.x + offset * spacing, y: center.y - (isEdge ? 0 : rise))
        }
    }

    private func drawTrackpad(_ context: inout GraphicsContext, time: TimeInterval) {
        let pad = Path(roundedRect: CGRect(x: 56, y: 11, width: 160, height: 90), cornerRadius: 15)
        context.fill(pad, with: .color(Palette.device))
        context.stroke(pad, with: .color(Palette.outline), lineWidth: 3)
        guard gesture.fingers > 0 else { return }
        let times = gesture.trackpadTimes
        let t = time.truncatingRemainder(dividingBy: times.cycle)
        let centres = Self.fingerCentres(gesture.fingers, center: CGPoint(x: 136, y: 60), spacing: 18, rise: 8)

        func offset(at t: Double) -> CGSize {
            guard gesture.trackpadClickDrag else { return .zero }
            let amount = Self.progress(t, from: times.open + 0.4, to: times.open + 0.8)
            return CGSize(width: 42 * amount, height: -18 * amount)
        }
        func dot(at t: Double) -> (lift: CGFloat, opacity: Double) {
            if t < 0.48 { let p = Self.progress(t, from: 0, to: 0.48); return (1, 0.85 * p) }
            if t < times.rest { let p = Self.progress(t, from: 0.48, to: times.rest); return (1 - p, 0.85 + 0.15 * p) }
            if t < times.lift { return (0, 1) }
            let p = Self.progress(t, from: times.lift, to: times.lift + 0.32)
            let gone = Self.progress(t, from: times.lift + 0.32, to: times.lift + 0.64)
            return (p, (1 - 0.15 * p) * (1 - gone))
        }

        for (lag, alpha) in [(0.2, 0.06), (0.15, 0.14), (0.1, 0.26), (0.05, 0.42)] where gesture.trackpadClickDrag {
            let past = t - lag
            guard past > times.open else { continue }
            let shift = offset(at: past)
            let state = dot(at: past)
            for centre in centres {
                context.fill(Self.circle(CGPoint(x: centre.x + shift.width, y: centre.y + shift.height - 7 * state.lift),
                                         10 * (1 + 0.22 * state.lift)),
                             with: .color(Palette.finger.opacity(alpha * state.opacity)))
            }
        }
        let shift = offset(at: t)
        let state = dot(at: t)
        for centre in centres {
            context.fill(Self.circle(CGPoint(x: centre.x + shift.width, y: centre.y + shift.height - 7 * state.lift),
                                     10 * (1 + 0.22 * state.lift)),
                         with: .color(Palette.finger.opacity(state.opacity)))
        }
        // The ring fills over the Rest time, around the fingers.
        if t >= times.rest, t < times.open + 0.32 {
            let fill = min(1, (t - times.rest) / max(gesture.trackpadRest, 0.01))
            let fade = t > times.open ? 1 - Self.progress(t, from: times.open, to: times.open + 0.32) : 1
            var ring = Path()
            ring.addArc(center: CGPoint(x: 136, y: 57), radius: CGFloat(gesture.fingers) * 7 + 10,
                        startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * fill), clockwise: false)
            context.stroke(ring, with: .color(Palette.lit.opacity(fade)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        Self.drawPulse(&context, at: CGPoint(x: 136, y: 57), diameter: 72, since: t - times.open)
    }

}
