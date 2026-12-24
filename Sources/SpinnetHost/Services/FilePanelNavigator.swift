import AppKit
import SpinnetCore

/// Takes the Open or Save panel in front to a folder, whichever App shows it.
/// macOS draws these panels for every App, and their Go to Folder field
/// (Shift-Command-G) is the one way into them from outside.
struct FilePanelNavigator {
    enum Key: Equatable {
        case goToFolder, selectAll, confirm
        case text(String)
    }

    struct Environment {
        var accessibility = HostAccessibility()
        var frontmost: () -> pid_t? = {
            Thread.isMainThread ? NSWorkspace.shared.frontmostApplication?.processIdentifier
                : DispatchQueue.main.sync { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        }
        var folderExists: (URL) -> Bool = { url in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
        var post: (Key) -> Bool = FilePanelNavigator.post
        var pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
        var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    }

    /// How macOS names these windows to Accessibility, in every language.
    private static let panelIdentifiers: Set = ["open-panel", "save-panel"] // Not localized: Accessibility identifiers
    private static let goToFolderIdentifier = "GoToWindow" // Not localized: an Accessibility identifier
    /// The whole visit fits in a scripted Action's time.
    static let timeout: TimeInterval = 3
    static let pollInterval: TimeInterval = 0.03
    /// The panel looks the path up as it changes, before Return takes it.
    static let lookupDelay: TimeInterval = 0.25

    var environment = Environment()

    /// False when no Open or Save panel is in front; nothing was pressed then.
    func goToFolder(_ folder: URL) throws -> Bool {
        guard environment.accessibility.native.trusted() else {
            throw PluginHostServiceError.systemPermissionDenied(.accessibility)
        }
        guard let app = environment.frontmost(), !windows(of: app).isDisjoint(with: Self.panelIdentifiers) else { return false }
        guard environment.folderExists(folder) else {
            throw PluginHostServiceError.unavailable("The folder does not exist")
        }
        let deadline = environment.now() + Self.timeout
        if !asksForFolder(app) {
            try press(.goToFolder, in: app)
            guard wait(until: deadline, { asksForFolder(app) }) else {
                throw PluginHostServiceError.failed("The Open or Save panel did not show Go to Folder")
            }
        }
        // Without the last slash a Save panel stops at the enclosing folder.
        let path = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
        try enter(path, in: app, deadline: deadline)
        environment.pause(Self.lookupDelay)
        try press(.confirm, in: app)
        guard wait(until: deadline, { !asksForFolder(app) }) else {
            throw PluginHostServiceError.failed("The Open or Save panel did not go to the folder")
        }
        return true
    }

    /// Writes the field itself where it allows that, since an input method
    /// may take typed characters for its own; types otherwise.
    private func enter(_ path: String, in app: pid_t, deadline: TimeInterval) throws {
        var field: AXUIElement?
        _ = wait(until: min(deadline, environment.now() + 0.5)) {
            field = focusedField(of: app)
            return field != nil
        }
        if let field, environment.accessibility.set(field, kAXValueAttribute as CFString, path as CFString) == .success,
           text(kAXValueAttribute, of: field) == path { return }
        try press(.selectAll, in: app)
        var rest = Substring(path)
        while !rest.isEmpty {
            var chunk = ""
            while let next = rest.first, chunk.isEmpty || (chunk + String(next)).utf16.count <= HostTextInserter.maximumUnitsPerEvent {
                chunk.append(next)
                rest.removeFirst()
            }
            try press(.text(chunk), in: app)
            environment.pause(HostTextInserter.strokeInterval)
        }
    }

    /// Presses only while the App whose panel was found is still in front.
    private func press(_ key: Key, in app: pid_t) throws {
        guard environment.frontmost() == app else {
            throw PluginHostServiceError.failed("The App left the front before its panel went to the folder")
        }
        guard environment.post(key) else {
            throw PluginHostServiceError.failed("The keyboard events could not be created")
        }
    }

    private func wait(until deadline: TimeInterval, _ condition: () -> Bool) -> Bool {
        while !condition() {
            guard environment.now() < deadline else { return false }
            environment.pause(Self.pollInterval)
        }
        return true
    }

    private func asksForFolder(_ app: pid_t) -> Bool { windows(of: app).contains(Self.goToFolderIdentifier) }

    /// The names of the focused window, the windows it is a sheet of, and the
    /// sheets on it: Apps differ in which of these they report as focused.
    private func windows(of app: pid_t) -> Set<String> {
        let application = AXUIElementCreateApplication(app)
        _ = environment.accessibility.timeout(application, 0.5)
        guard let focused = element(kAXFocusedWindowAttribute, of: application) else { return [] }
        var names: Set<String> = []
        var window: AXUIElement? = focused
        while let current = window, names.count < 4, text(kAXRoleAttribute, of: current) != kAXApplicationRole {
            names.insert(text(kAXIdentifierAttribute, of: current) ?? "")
            window = element(kAXParentAttribute, of: current)
        }
        var sheets = self.sheets(on: focused)
        for _ in 0..<3 where !sheets.isEmpty {
            names.formUnion(sheets.compactMap { text(kAXIdentifierAttribute, of: $0) })
            sheets = sheets.flatMap(self.sheets(on:))
        }
        return names
    }

    private func sheets(on window: AXUIElement) -> [AXUIElement] {
        let children = environment.accessibility.copy(window, kAXChildrenAttribute as CFString).1 as? [AXUIElement] ?? []
        return children.filter { text(kAXRoleAttribute, of: $0) == kAXSheetRole }
    }

    private func focusedField(of app: pid_t) -> AXUIElement? {
        guard let focused = element(kAXFocusedUIElementAttribute, of: AXUIElementCreateApplication(app)),
              [kAXTextFieldRole, kAXComboBoxRole].contains(text(kAXRoleAttribute, of: focused)) else { return nil }
        return focused
    }

    private func element(_ attribute: String, of element: AXUIElement) -> AXUIElement? {
        guard let value = environment.accessibility.copy(element, attribute as CFString).1,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func text(_ attribute: String, of element: AXUIElement) -> String? {
        environment.accessibility.copy(element, attribute as CFString).1 as? String
    }

    /// Posted as the keyboard's own events are, because macOS draws the panel
    /// in another process that events sent to the App do not reach. The
    /// private source keeps keys the user still holds out of them.
    private static func post(_ key: Key) -> Bool {
        let (code, flags, characters): (CGKeyCode, CGEventFlags, String?) = {
            switch key {
            case .goToFolder: return (0x05, [.maskCommand, .maskShift], nil)
            case .selectAll: return (0x00, .maskCommand, nil)
            case .confirm: return (0x24, [], nil)
            case .text(let text): return (0x00, [], text)
            }
        }()
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return false }
            event.flags = flags
            if let characters {
                let units = Array(characters.utf16)
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            event.post(tap: .cghidEventTap)
        }
        return true
    }
}
