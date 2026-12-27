import AppKit

/// Input as `PinnedWindows` needs it. It never says which key was typed.
enum PinnedWindowInput: Equatable {
    /// A button went down or up, at a global point from the top-left of the
    /// primary display.
    case button(CGPoint, isDown: Bool)
    /// Return, Enter, or a key with Command: these open and switch windows.
    case command

    init?(type: CGEventType, keyCode: Int64, flags: CGEventFlags, location: CGPoint) {
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            self = .button(location, isDown: true)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            self = .button(location, isDown: false)
        case .keyDown where flags.contains(.maskCommand) || keyCode == 36 || keyCode == 76:
            self = .command
        default:
            return nil
        }
    }
}

/// Runs its handler before input reaches any App, and passes the input on
/// unchanged. An active tap, rather than a listen-only one, keeps the required
/// System Permission at Accessibility.
final class InputTap {
    private static let types: [CGEventType] = [
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
        .keyDown,
    ]

    private let handler: (PinnedWindowInput) -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    init?(handler: @escaping (PinnedWindowInput) -> Void) {
        self.handler = handler
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.types.reduce(0) { $0 | CGEventMask(1) << $1.rawValue },
            callback: { _, type, event, context in
                if let context {
                    Unmanaged<InputTap>.fromOpaque(context).takeUnretainedValue().receive(type, event)
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        guard let tap else { return nil }
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    /// The callback holds no reference, so the last one goes on the main
    /// thread, where the callback runs.
    deinit {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        default:
            guard let input = PinnedWindowInput(type: type, keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                                                flags: event.flags, location: event.location) else { return }
            handler(input)
        }
    }
}
