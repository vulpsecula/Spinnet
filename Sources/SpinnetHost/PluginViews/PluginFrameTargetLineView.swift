import AppKit
import SpinnetCore

final class PluginFrameTargetLineView: PageLayoutView {
    private let divider = HostView()
    private let icon = NSImageView()
    private let prefix = HostLabel(style: HostStyle.Settings.Font.bodySm, color: .secondaryLabelColor)
    private let name = HostLabel(style: HostStyle.Settings.Font.bodySmStrong)

    override init() {
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityChildren([])
        for label in [prefix, name] {
            label.accessibilityKind = .hidden
            label.lineLimit = 1
        }
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 3
        icon.layer?.masksToBounds = true
        icon.setAccessibilityElement(false)
        for view in [divider, icon, prefix, name] as [NSView] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(text: String?, app: InsertionTargetApp?) {
        isHidden = text == nil
        setAccessibilityValue(text)
        prefix.text = app == nil ? text ?? "" : localized("Insert into")
        name.text = app?.name ?? ""
        icon.image = app.flatMap { NSRunningApplication(processIdentifier: $0.processIdentifier)?.icon }
            ?? (app == nil ? nil : NSImage(systemSymbolName: "app", accessibilityDescription: nil))
        icon.isHidden = app == nil
        invalidatePageLayout()
    }

    override func updateLayerColors() {
        divider.layer?.backgroundColor = HostStyle.Settings.cardLine.cgColor
    }

    static let dividerThickness = HostStyle.Settings.hairline

    override func size(forWidth width: CGFloat) -> NSSize {
        .init(width: width, height: HostStyle.Settings.Control.md)
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s5
        let line = Self.dividerThickness
        let prefixSize = prefix.size(forWidth: max(1, bounds.width - 2 * inset))
        place(divider, y: 0, size: .init(width: bounds.width, height: line))
        place(prefix, x: inset, y: (bounds.height - prefixSize.height) / 2, size: prefixSize)
        guard !icon.isHidden else { return }
        let iconSize: CGFloat = 14
        let x = prefix.frame.maxX + HostStyle.Settings.Space.s2
        place(icon, x: x, y: (bounds.height - iconSize) / 2, size: .init(width: iconSize, height: iconSize))
        let nameX = icon.frame.maxX + HostStyle.Settings.Space.s2
        let size = name.size(forWidth: max(1, bounds.width - nameX - inset))
        place(name, x: nameX, y: (bounds.height - size.height) / 2, size: size)
    }
}
