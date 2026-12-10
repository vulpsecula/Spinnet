import AppKit

/// The Configuration Sheet's choice of the user's own Menu Item Icon: a
/// system symbol picker, and a reset to the Plugin's default.
enum MenuItemIconPicker {
    static func symbols(matching query: String) -> [String] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let offered = catalog.filter { query.isEmpty || $0.contains(query) }
        guard !query.isEmpty, !offered.contains(query), isDrawable(query) else { return offered }
        return [query] + offered
    }

    static func isDrawable(_ name: String) -> Bool {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }

    /// Common system symbols, by the kinds of thing a Menu Item does.
    private static let catalog: [String] = [
        "star", "star.fill", "heart", "heart.fill", "bolt", "bolt.fill", "flag", "bookmark", "tag", "bell",
        "app", "square.grid.2x2", "macwindow", "rectangle.split.2x1", "arrow.up.left.and.arrow.down.right",
        "arrow.down.right.and.arrow.up.left", "rectangle.lefthalf.filled", "rectangle.righthalf.filled",
        "music.note", "play", "pause", "playpause", "forward", "backward", "speaker.wave.2", "speaker.slash",
        "mic", "camera", "camera.viewfinder", "photo", "film", "headphones",
        "text.cursor", "textformat", "character.bubble", "globe", "translate", "doc.text", "note.text",
        "pencil", "highlighter", "quote.bubble", "list.bullet", "checklist",
        "doc.on.clipboard", "clipboard", "doc.on.doc", "scissors", "paperclip",
        "folder", "doc", "archivebox", "tray", "trash", "externaldrive", "square.and.arrow.up",
        "safari", "link", "magnifyingglass", "network", "envelope", "paperplane", "message", "phone",
        "terminal", "chevron.left.forwardslash.chevron.right", "hammer", "wrench.and.screwdriver", "ladybug",
        "shippingbox", "cpu", "memorychip", "gearshape", "slider.horizontal.3", "power", "lock", "key",
        "moon", "sun.max", "cup.and.saucer", "display", "keyboard", "computermouse", "battery.100",
        "wifi", "clock", "timer", "calendar", "alarm", "house", "person", "person.2", "map", "location",
        "cart", "creditcard", "chart.bar", "function", "sparkles", "wand.and.stars", "lightbulb", "leaf",
    ].filter(isDrawable)
}
