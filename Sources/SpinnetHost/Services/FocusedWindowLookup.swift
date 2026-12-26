import AppKit

enum FocusedWindowLookup {
    static func read(
        systemFocusedApplication: () -> AXUIElement?,
        frontmostProcessIdentifier: () -> pid_t?,
        applicationForProcessIdentifier: (pid_t) -> AXUIElement,
        focusedWindow: (AXUIElement) -> AXUIElement?
    ) -> AXUIElement? {
        if let application = systemFocusedApplication() {
            return focusedWindow(application)
        }

        // Some applications expose a focused window by
        // PID while the system-wide AXFocusedApplication value is absent.
        // Do not accept that window if another application took focus during
        // the read. The provider also compares window identity before writing.
        guard let pid = frontmostProcessIdentifier(), pid > 0,
              let window = focusedWindow(applicationForProcessIdentifier(pid)),
              frontmostProcessIdentifier() == pid else { return nil }
        return window
    }
}
