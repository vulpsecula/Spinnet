import AppKit

enum SpinnetMark {
    static func templateImage(side: CGFloat) -> NSImage? {
        // The launcher copies this vector template into the app; SwiftPM
        // launches and tests use the module resource bundle instead.
        let url = Bundle.main.url(forResource: "StatusItemTemplate", withExtension: "pdf") // Not localized: a resource name
            ?? Bundle.module.url(forResource: "StatusItemTemplate", withExtension: "pdf") // Not localized: a resource name
        guard let url, let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: side, height: side)
        image.isTemplate = true
        return image
    }
}
