import AppKit

/// Runs its handler before a left click reaches any App, and passes the click
/// on unchanged. An active tap, rather than a listen-only one, keeps the
/// required System Permission at Accessibility.
final class LeftClickTap {
    private let handler: (CGPoint) -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    /// `handler` gets a global point from the top-left of the primary display.
    init?(handler: @escaping (CGPoint) -> Void) {
        self.handler = handler
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventType.leftMouseDown.rawValue,
            callback: { _, type, event, context in
                if let context {
                    Unmanaged<LeftClickTap>.fromOpaque(context).takeUnretainedValue().receive(type, event)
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
            handler(event.location)
        }
    }
}
