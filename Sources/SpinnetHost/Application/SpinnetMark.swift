import AppKit

/// Spinnet's mark: the Status Item's own drawing (Resources/IconDesign/StatusItem.svg,
/// shipped as StatusItemTemplate.pdf). Every place that shows the mark loads it here,
/// so the Status Item, the menu bar preview and Settings Navigation stay one drawing.
enum SpinnetMark {
    /// The template image at `side` points, or nil when the resource is missing.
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
