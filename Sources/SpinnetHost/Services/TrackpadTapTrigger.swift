import AppKit

enum TrackpadTrigger: String, CaseIterable, Equatable {
    case off
    case threeFingers = "three-finger-tap" // Not localized: a file path or saved key
    case fourFingers = "four-finger-tap" // Not localized: a file path or saved key

    var fingerCount: Int? {
        switch self {
        case .off: return nil
        case .threeFingers: return 3
        case .fourFingers: return 4
        }
    }

    var displayName: String {
        switch self {
        case .off: return localized("Off")
        case .threeFingers: return localized("Three Fingers")
        case .fourFingers: return localized("Four Fingers")
        }
    }
}

struct TrackpadTouch: Equatable {
    let id: Int
    let position: CGPoint
}

struct TrackpadTouchFrame: Equatable {
    static let typicalDeviceSize = CGSize(width: 453, height: 283)

    let time: TimeInterval
    let touches: [TrackpadTouch]
    var deviceSize = typicalDeviceSize

    var positions: [Int: CGPoint] {
        Dictionary(touches.map { ($0.id, $0.position) }, uniquingKeysWith: { first, _ in first })
    }
}

enum TrackpadInput: Equatable {
    case frame(TrackpadTouchFrame)
    case leftMouse(CGEventType, at: CGPoint)
}

enum TrackpadTapEvent: Equatable {
    case began
    case tap
    case cancelled
}

/// A hold is claimed by the trigger while the fingers are still down; the lift
/// that follows it must not count as a tap.
struct TrackpadTapClassifier {
    static let landingWindow: TimeInterval = 0.15
    static let tapDuration: TimeInterval = 0.35
    static let movementLimit: CGFloat = 0.04

    let fingerCount: Int

    private enum Phase {
        case idle
        case landing
        case down
        case lifting
        case rejected
    }

    private var phase = Phase.idle
    private var firstLanding: TimeInterval = 0
    private var origins: [Int: CGPoint] = [:]

    init(fingerCount: Int) {
        self.fingerCount = fingerCount
    }

    mutating func receive(_ frame: TrackpadTouchFrame) -> TrackpadTapEvent? {
        let touches = frame.touches
        if touches.isEmpty { return lift(at: frame.time) }
        switch phase {
        case .rejected:
            return nil
        case .idle:
            phase = .landing
            firstLanding = frame.time
            origins = [:]
        case .landing, .down, .lifting:
            break
        }

        let landed = touches.filter { origins[$0.id] == nil }
        if phase == .down || phase == .lifting, !landed.isEmpty { return reject() }
        for touch in landed { origins[touch.id] = touch.position }
        if touches.contains(where: { moved($0) }) || touches.count > fingerCount { return reject() }

        switch phase {
        case .landing:
            guard frame.time - firstLanding <= Self.landingWindow else { return reject() }
            guard touches.count == fingerCount else { return nil }
            phase = .down
            return .began
        case .down:
            if touches.count < fingerCount { phase = .lifting }
            return nil
        default:
            return nil
        }
    }

    mutating func claimHold() -> Bool {
        guard phase == .down else { return false }
        phase = .rejected
        return true
    }

    private mutating func lift(at time: TimeInterval) -> TrackpadTapEvent? {
        let previous = phase
        phase = .idle
        origins = [:]
        switch previous {
        case .down, .lifting:
            return time - firstLanding <= Self.tapDuration ? .tap : .cancelled
        case .idle, .landing, .rejected:
            return nil
        }
    }

    private mutating func reject() -> TrackpadTapEvent? {
        let began = phase == .down || phase == .lifting
        phase = .rejected
        return began ? .cancelled : nil
    }

    private func moved(_ touch: TrackpadTouch) -> Bool {
        guard let origin = origins[touch.id] else { return false }
        return hypot(touch.position.x - origin.x, touch.position.y - origin.y) > Self.movementLimit
    }
}

/// An active tap, rather than a listen-only one, keeps the required System
/// Permission at Accessibility. Touches always pass on unchanged; left-button
/// events pass too, except while Spinnet has taken the fingers, so that
/// three-finger drag does not click the Menu.
final class QuartzTrackpadTouchTap: MouseEventTapConnection {
    /// `NSEvent.EventType.gesture`, which `CGEventType` does not name.
    static let gestureEventType = UInt32(NSEvent.EventType.gesture.rawValue)

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let handler: (TrackpadInput) -> Bool

    private init(handler: @escaping (TrackpadInput) -> Bool) {
        self.handler = handler
    }

    static func connect(handler: @escaping (TrackpadInput) -> Bool) -> MouseEventTapConnection? {
        let connection = QuartzTrackpadTouchTap(handler: handler)
        let mask = (CGEventMask(1) << CGEventMask(gestureEventType))
            | (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseDragged.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let keeps = Unmanaged<QuartzTrackpadTouchTap>.fromOpaque(context)
                    .takeUnretainedValue().receive(type: type, event: event)
                return keeps ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(connection).toOpaque()
        ) else { return nil }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        connection.tap = tap
        connection.source = source
        connection.enable()
        return connection
    }

    private func receive(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            enable()
            return false
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp:
            let location = NSEvent(cgEvent: event)?.locationInWindow ?? NSEvent.mouseLocation
            return handler(.leftMouse(type, at: location))
        default:
            guard type.rawValue == Self.gestureEventType,
                  let gesture = NSEvent(cgEvent: event) else { return false }
            _ = handler(.frame(Self.frame(of: gesture)))
            return false
        }
    }

    static func frame(of event: NSEvent) -> TrackpadTouchFrame {
        let fingers = event.allTouches()
            .filter { !$0.isResting && !$0.phase.isDisjoint(with: [.began, .moved, .stationary]) }
        let touches = fingers
            .map { TrackpadTouch(id: ($0.identity as AnyObject).hash, position: $0.normalizedPosition) }
            .sorted { $0.id < $1.id }
        let size = fingers.first?.deviceSize ?? .zero
        return TrackpadTouchFrame(time: event.timestamp, touches: touches,
                                  deviceSize: size.width > 0 && size.height > 0 ? size : TrackpadTouchFrame.typicalDeviceSize)
    }

    var isEnabled: Bool {
        tap.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false
    }

    func enable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    func invalidate() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
    }

    deinit { invalidate() }
}
