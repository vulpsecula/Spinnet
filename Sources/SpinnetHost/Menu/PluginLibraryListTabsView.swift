import AppKit

final class PluginLibraryListTabsView: PluginLibraryLayout {
    private let line: PluginLibraryLine
    private let rule = PluginLibraryRule()

    init(installed: Int, updates: Int?, selected: PluginLibraryPresentation.LibraryList, select: @escaping (PluginLibraryPresentation.LibraryList) -> Void) {
        func button(_ value: PluginLibraryPresentation.LibraryList, title: String, dot: Bool) -> PluginLibraryButton {
            let active = selected == value
            let target = PluginLibraryListTabContent(title: title, active: active, dot: dot)
            let button = PluginLibraryButton(title: title, content: target) { select(value) }
            button.selected = active
            return button
        }
        var buttons = [button(.installed, title: localized("Installed (\(installed))"), dot: false)]
        if let updates { buttons.append(button(.updates, title: localized("Updates (\(updates))"), dot: updates > 0)) }
        line = PluginLibraryLine(buttons, spacing: 22)
        super.init()
        addSubview(line)
        addSubview(rule)
        line.group(localized("Installed or Updates"))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize { line.measure(width: width) }

    override func placeContent() {
        line.frame = NSRect(origin: .zero, size: line.measure(width: bounds.width))
        let hairline = pixelRounded(0.5, .toNearestOrEven)
        rule.frame = NSRect(x: 0, y: bounds.height - hairline, width: bounds.width, height: hairline)
    }
}

final class PluginLibraryListTabContent: PluginLibraryLayout {
    private let label: HostLabel
    private let underline = CALayer()
    private let dot: CALayer?
    private let roundsUnderline: Bool

    init(title: String, active: Bool, dot: Bool, roundsUnderline: Bool = true) {
        self.roundsUnderline = roundsUnderline
        label = .library(title, weight: active ? .semibold : .medium,
                         color: active ? HostStyle.Chrome.label : HostStyle.Chrome.secondary, lines: 1)
        self.dot = dot ? CALayer() : nil
        super.init()
        addSubview(label)
        if active { layer?.addSublayer(underline) }
        if let marker = self.dot { layer?.addSublayer(marker) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize {
        let size = label.librarySize(width: width)
        return NSSize(width: size.width + 8 + (dot == nil ? 0 : 9), height: size.height + 9)
    }

    override func placeContent() {
        let size = label.librarySize()
        place(label, x: 4, y: 0, width: size.width, height: size.height)
        withoutLayerActions {
            let thickness = roundsUnderline ? pixelRounded(2.5, .toNearestOrEven) : 2.5
            underline.frame = NSRect(x: 0, y: bounds.height - thickness, width: bounds.width, height: thickness)
            underline.cornerRadius = thickness / 2
            dot?.frame = NSRect(x: 7 + size.width, y: -1, width: 6, height: 6)
            dot?.cornerRadius = 3
        }
    }

    override func updateLayerColors() {
        underline.backgroundColor = NSColor.controlAccentColor.cgColor
        dot?.backgroundColor = underline.backgroundColor
    }
}
