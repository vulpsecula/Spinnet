import AppKit
import Carbon

/// Showing a test window for inspection must never connect it to the user's input.
public enum HostSystemInput {
    @MainActor
    package static func setCursor(_ cursor: NSCursor) {
        guard !HostScreenPresence.isRunningTests else { return }
        cursor.set()
    }

    public static func tapCreate(tap: CGEventTapLocation, place: CGEventTapPlacement,
                                 eventsOfInterest: CGEventMask, callback: CGEventTapCallBack,
                                 userInfo: UnsafeMutableRawPointer?) -> CFMachPort? {
        guard !HostScreenPresence.isRunningTests else { return nil }
        return CGEvent.tapCreate(tap: tap, place: place, options: .defaultTap,
                                 eventsOfInterest: eventsOfInterest, callback: callback, userInfo: userInfo)
    }

    public static func monitor(matching mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) -> Any? {
        guard !HostScreenPresence.isRunningTests else { return nil }
        return NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler)
    }

    public static func registerHotKey(_ keyCode: UInt32, _ modifiers: UInt32, _ id: EventHotKeyID) -> (() -> Void)? {
        guard !HostScreenPresence.isRunningTests else { return nil }
        var key: EventHotKeyRef?
        guard RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &key) == noErr,
              let key else { return nil }
        return { UnregisterEventHotKey(key) }
    }

    public static func post(_ event: CGEvent, at tap: CGEventTapLocation) {
        guard !HostScreenPresence.isRunningTests else { return }
        event.post(tap: tap)
    }

    public static func post(_ event: CGEvent, to process: pid_t) {
        guard !HostScreenPresence.isRunningTests else { return }
        event.postToPid(process)
    }
}
