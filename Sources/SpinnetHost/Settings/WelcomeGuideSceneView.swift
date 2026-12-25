import AppKit
import UniformTypeIdentifiers

/// What stands on the Welcome Guide's drawn screen.
enum WelcomeGuideScene: Equatable {
    enum Place { case aside, centred, maximised }
    enum Folder { case invoices, documents, website }

    /// A window with a note in it.
    case document(Place, history: Bool = false, pasted: Bool = false)
    case finder(Folder, showsHidden: Bool = false)
    /// A code editor choosing a folder in the Open panel.
    case openPanel(Folder)

    var front: WelcomeGuideLesson.FrontApp {
        switch self {
        case .document: .any
        case .finder: .finder
        case .openPanel: .codeEditor
        }
    }
}

/// A drawn screen for the Welcome Guide's lessons: a menu bar naming the App
/// in front, and its window. A picture: VoiceOver reads the step's column.
final class WelcomeGuideSceneView: HostView {
    private(set) var scene = WelcomeGuideScene.document(.aside)
    private let menuBar = WelcomeGuideMenuBar()
    private let document = WelcomeGuideDocumentWindow()
    private let finder = WelcomeGuideFinderWindow()
    private let editor = WelcomeGuideEditorWindow()
    /// Below the menu bar, down to what the stage keeps at its foot.
    var footInset: CGFloat = 0 { didSet { if footInset != oldValue { needsLayout = true } } }

    override init() {
        super.init()
        setAccessibilityElement(false)
        // Drawn at one size, whatever the Text Size: a picture of a screen.
        updateHostEnvironment { $0.textScale = 1 }
        for view in [document, finder, editor, menuBar] as [NSView] { addSubview(view) }
        apply()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func accessibilityChildren() -> [Any]? { [] }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return [] }
        return super.accessibilityAttributeValue(attribute)
    }

    func show(_ scene: WelcomeGuideScene, animated: Bool) {
        guard self.scene != scene else { return }
        self.scene = scene
        if animated { HostMotion.layout.animate { apply(animated: true) } } else { apply() }
    }

    /// Where the pointer goes to choose something on the scene, nil when it
    /// has nothing to choose.
    var pointerTarget: CGPoint? {
        guard case .document(_, history: true, _) = scene else { return nil }
        return document.chosenCopy.map { convert($0, from: document) }
    }

    private func apply(animated: Bool = false) {
        menuBar.title = scene.front.name
        for (window, front) in [(document, .any), (finder, .finder), (editor, .codeEditor)] as [(NSView, WelcomeGuideLesson.FrontApp)] {
            let target = animated ? window.animator() : window
            target.alphaValue = scene.front == front ? 1 : 0
        }
        switch scene {
        case let .document(_, history, pasted): document.show(history: history, pasted: pasted, animated: animated)
        case let .finder(folder, showsHidden): finder.show(folder, showsHidden: showsHidden, animated: animated)
        case let .openPanel(folder): editor.panel.show(folder, animated: animated)
        }
        placeWindows(animated: animated)
    }

    private var screen: NSRect {
        let top = WelcomeGuideMenuBar.height
        return NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top - footInset))
            .insetBy(dx: HostStyle.Settings.Space.s2, dy: HostStyle.Settings.Space.s2)
    }

    private func placeWindows(animated: Bool) {
        let screen = screen
        guard screen.width > 0, screen.height > 0 else { return }
        func centred(_ width: CGFloat, _ height: CGFloat) -> NSRect {
            let size = NSSize(width: pixelRounded(screen.width * width), height: pixelRounded(screen.height * height))
            return NSRect(x: pixelRounded(screen.midX - size.width / 2), y: pixelRounded(screen.midY - size.height / 2),
                          width: size.width, height: size.height)
        }
        if case let .document(place, _, _) = scene {
            var frame = centred(0.62, 0.56)
            if place == .aside { frame.origin = CGPoint(x: screen.minX + HostStyle.Settings.Space.s1, y: screen.minY + HostStyle.Settings.Space.s2) }
            if place == .maximised { frame = screen }
            (animated ? document.animator() : document).frame = frame
        }
        finder.frame = centred(0.86, 0.66)
        editor.frame = centred(0.92, 0.84)
    }

    override func layout() {
        super.layout()
        menuBar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: WelcomeGuideMenuBar.height)
        placeWindows(animated: false)
    }
}

private final class WelcomeGuideMenuBar: HostView {
    static let height: CGFloat = 26
    private let app = HostLabel(style: HostStyle.Settings.Font.bodySmStrong)
    private let menus = [localized("File"), localized("Edit"), localized("View")].map {
        HostLabel($0, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.body)
    }

    var title: String {
        get { app.text }
        set {
            app.text = newValue
            needsLayout = true
        }
    }

    override init() {
        super.init()
        setAccessibilityElement(false)
        for label in [app] + menus { addSubview(label) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() { layer?.backgroundColor = HostStyle.Chrome.glass(0.62).cgColor }

    override func layout() {
        super.layout()
        var x = HostStyle.Settings.Space.s4
        for label in [app] + menus {
            let size = label.intrinsicContentSize
            label.frame = NSRect(x: x, y: pixelRounded((bounds.height - size.height) / 2), width: size.width, height: size.height)
            x = label.frame.maxX + HostStyle.Settings.Space.s4
        }
    }
}

/// A drawn window: the title bar with its three buttons over the App's own
/// content, which starts at the top left so that it stays as the window grows.
private class WelcomeGuideDrawnWindow: HostView {
    static let titleBar: CGFloat = 34
    let title = HostLabel(style: HostStyle.Settings.Font.bodyStrong)
    let content = HostView()
    private let sheet = CALayer()
    private let buttons = (0..<3).map { _ in CALayer() }

    override init() {
        super.init()
        setAccessibilityElement(false)
        layer?.masksToBounds = false
        layer?.shadowOffset = CGSize(width: 0, height: 10)
        layer?.shadowRadius = 22
        sheet.cornerRadius = HostStyle.Settings.Radius.lg
        sheet.cornerCurve = .continuous
        sheet.borderWidth = 1
        layer?.addSublayer(sheet)
        for button in buttons {
            button.cornerRadius = 5.5
            layer?.addSublayer(button)
        }
        content.layer?.masksToBounds = true
        content.layer?.cornerRadius = HostStyle.Settings.Radius.lg
        content.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        addSubview(content)
        addSubview(title)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        sheet.backgroundColor = HostStyle.Chrome.glass(1).cgColor
        sheet.borderColor = HostStyle.Chrome.line(0.08).cgColor
        layer?.shadowColor = HostStyle.Chrome.shadow.cgColor
        layer?.shadowOpacity = effectiveAppearance.isDark ? 0.4 : 0.18
        for (button, color) in zip(buttons, [HostStyle.Status.failed, .systemYellow, HostStyle.Status.done]) {
            button.backgroundColor = color.cgColor
        }
    }

    override func layout() {
        super.layout()
        sheet.frame = bounds
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: sheet.cornerRadius, cornerHeight: sheet.cornerRadius, transform: nil)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: 14 + CGFloat(index) * 18, y: (Self.titleBar - 11) / 2, width: 11, height: 11)
        }
        let size = title.intrinsicContentSize
        title.frame = NSRect(x: 78, y: pixelRounded((Self.titleBar - size.height) / 2),
                             width: min(size.width, max(0, bounds.width - 90)), height: size.height)
        content.frame = NSRect(x: 0, y: Self.titleBar, width: bounds.width, height: max(0, bounds.height - Self.titleBar))
    }
}

/// Rows of text nobody has to read.
private final class WelcomeGuideTextLines: HostView {
    private let lines: [(indent: CGFloat, width: CGFloat, tinted: Bool)]
    private let bars: [CALayer]
    private static let pitch: CGFloat = 19

    init(_ lines: [(indent: CGFloat, width: CGFloat, tinted: Bool)]) {
        self.lines = lines
        bars = lines.map { _ in CALayer() }
        super.init()
        for (bar, line) in zip(bars, lines) {
            bar.cornerRadius = 3.5
            // An empty row would still draw its rounded ends.
            bar.isHidden = line.width == 0
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: 300, height: CGFloat(lines.count) * Self.pitch) }

    override func updateLayerColors() {
        for (bar, line) in zip(bars, lines) {
            bar.backgroundColor = (line.tinted ? HostStyle.faded(HostStyle.accent, 0.4) : HostStyle.Chrome.well(0.12)).cgColor
        }
    }

    override func layout() {
        super.layout()
        for (index, line) in lines.enumerated() {
            bars[index].frame = CGRect(x: line.indent, y: CGFloat(index) * Self.pitch + 6, width: line.width, height: 7)
        }
    }
}

/// The note the window and clipboard Actions work on.
private final class WelcomeGuideDocumentWindow: WelcomeGuideDrawnWindow {
    private let heading = HostLabel(localized("Weekend Trip"), style: HostStyle.Settings.Font.titleSm)
    private let lines = WelcomeGuideTextLines([(0, 228, false), (0, 176, false), (0, 206, false)])
    private let pasted = HostLabel(WelcomeGuideCopies.texts[WelcomeGuideCopies.chosen], style: HostStyle.Settings.Font.body, color: HostStyle.accent)
    private let copies = WelcomeGuideCopies()

    override init() {
        super.init()
        title.text = WelcomeGuideLesson.FrontApp.any.name
        for view in [heading, lines, pasted] as [NSView] { content.addSubview(view) }
        // The panel floats over the window's edge, as the real one does.
        addSubview(copies)
        pasted.alphaValue = 0
        copies.alphaValue = 0
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func show(history: Bool, pasted showsPasted: Bool, animated: Bool) {
        (animated ? copies.animator() : copies).alphaValue = history ? 1 : 0
        (animated ? pasted.animator() : pasted).alphaValue = showsPasted ? 1 : 0
    }

    /// The copy the pointer picks, in this window.
    var chosenCopy: CGPoint? {
        layoutSubtreeIfNeeded()
        return CGPoint(x: copies.frame.minX + copies.frame.width * 0.6, y: copies.frame.minY + copies.chosenRow.midY)
    }

    override func layout() {
        super.layout()
        let x = HostStyle.Settings.Space.s5
        let size = heading.intrinsicContentSize
        heading.frame = NSRect(x: x, y: HostStyle.Settings.Space.s3, width: size.width, height: size.height)
        lines.frame = NSRect(origin: CGPoint(x: x, y: heading.frame.maxY + HostStyle.Settings.Space.s3), size: lines.intrinsicContentSize)
        let line = pasted.intrinsicContentSize
        pasted.frame = NSRect(x: x, y: lines.frame.maxY + HostStyle.Settings.Space.s1, width: line.width, height: line.height)
        let panel = copies.intrinsicContentSize
        copies.frame = NSRect(x: pixelRounded(bounds.midX - panel.width / 2), y: pixelRounded(content.frame.minY + pasted.frame.minY),
                              width: panel.width, height: panel.height)
    }
}

/// Clipboard History's list, with what was copied earlier.
private final class WelcomeGuideCopies: HostView {
    static var texts: [String] {
        [localized("See you on Friday at three."), localized("42 Garden Street, second floor"),
         "spinnet.vulpsecula.com"] // Not localized: a web address
    }
    static let chosen = 1
    private static let rowHeight: CGFloat = 32
    private static let header: CGFloat = 32
    private let title = HostLabel(localized("Clipboard History"), style: HostStyle.Settings.Font.bodySmStrong, color: HostStyle.Chrome.secondary)
    private let rows = texts.enumerated().map { index, text in
        HostLabel(text, style: HostStyle.Settings.Font.body, color: index == chosen ? .white : HostStyle.Chrome.label)
    }
    private let selection = CALayer()

    override init() {
        super.init()
        layer?.masksToBounds = false
        layer?.cornerRadius = HostStyle.Settings.Radius.lg
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.shadowOffset = CGSize(width: 0, height: 8)
        layer?.shadowRadius = 18
        selection.cornerRadius = HostStyle.Settings.Radius.sm
        layer?.addSublayer(selection)
        for label in [title] + rows { addSubview(label) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 268, height: Self.header + CGFloat(rows.count) * Self.rowHeight + HostStyle.Settings.Space.s2)
    }

    var chosenRow: NSRect {
        NSRect(x: 0, y: Self.header + CGFloat(Self.chosen) * Self.rowHeight, width: bounds.width, height: Self.rowHeight)
    }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.Chrome.glass(1).cgColor
        layer?.borderColor = HostStyle.Chrome.line(0.08).cgColor
        layer?.shadowColor = HostStyle.Chrome.shadow.cgColor
        layer?.shadowOpacity = effectiveAppearance.isDark ? 0.45 : 0.22
        selection.backgroundColor = HostStyle.accent.cgColor
    }

    override func layout() {
        super.layout()
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: HostStyle.Settings.Radius.lg,
                                   cornerHeight: HostStyle.Settings.Radius.lg, transform: nil)
        let inset = HostStyle.Settings.Space.s4
        func place(_ label: HostLabel, in y: CGFloat, height: CGFloat) {
            let size = label.intrinsicContentSize
            label.frame = NSRect(x: inset, y: pixelRounded(y + (height - size.height) / 2),
                                 width: min(size.width, bounds.width - 2 * inset), height: size.height)
        }
        place(title, in: 0, height: Self.header)
        for (index, row) in rows.enumerated() {
            place(row, in: Self.header + CGFloat(index) * Self.rowHeight, height: Self.rowHeight)
        }
        selection.frame = chosenRow.insetBy(dx: HostStyle.Settings.Space.s2, dy: 0)
    }
}

extension WelcomeGuideScene.Folder {
    fileprivate struct Item {
        let name: String
        var isFolder = false
        var isHidden = false
    }

    fileprivate var name: String {
        switch self {
        case .invoices: localized("Invoices")
        case .documents: localized("Documents")
        case .website: localized("Website")
        }
    }

    fileprivate func items(showsHidden: Bool) -> [Item] {
        let items: [Item] = switch self {
        case .invoices:
            [Item(name: "2025-10.pdf"), Item(name: "2025-11.pdf"), Item(name: "2025-12.pdf")] // Not localized: file names
        case .documents:
            [
                Item(name: localized("Invoices"), isFolder: true), Item(name: localized("Photos"), isFolder: true),
                Item(name: localized("Website"), isFolder: true), Item(name: "notes.txt"), // Not localized: a file name
                Item(name: ".config", isFolder: true, isHidden: true), Item(name: ".gitignore", isHidden: true) // Not localized: file names
            ]
        case .website:
            [
                Item(name: "images", isFolder: true), Item(name: "app.js"), Item(name: "index.html"), // Not localized: file names
                Item(name: "style.css") // Not localized: a file name
            ]
        }
        return items.filter { showsHidden || !$0.isHidden }
    }
}

extension WelcomeGuideScene.Folder.Item {
    fileprivate var icon: NSImage {
        isFolder ? NSWorkspace.shared.icon(for: .folder) : NSWorkspace.shared.icon(for: .data)
    }
}

/// Changes one content for another in the same place.
private class WelcomeGuideCrossfade: HostView {
    private(set) var current: NSView?

    func change(to view: NSView, animated: Bool) {
        let old = current
        current = view
        view.frame = bounds
        addSubview(view)
        guard animated, let old else {
            old?.removeFromSuperview()
            return
        }
        view.alphaValue = 0
        HostMotion.openClose.animate({
            view.animator().alphaValue = 1
            old.animator().alphaValue = 0
        }, completion: { old.removeFromSuperview() })
    }

    override func layout() {
        super.layout()
        current?.frame = bounds
    }
}

/// A Finder window in icon view.
private final class WelcomeGuideFinderWindow: WelcomeGuideDrawnWindow {
    private var folder: WelcomeGuideScene.Folder?
    private var showsHidden = false
    private let items = WelcomeGuideCrossfade()

    override init() {
        super.init()
        content.addSubview(items)
        show(.documents, showsHidden: false, animated: false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func show(_ folder: WelcomeGuideScene.Folder, showsHidden: Bool, animated: Bool) {
        guard folder != self.folder || showsHidden != self.showsHidden else { return }
        self.folder = folder
        self.showsHidden = showsHidden
        title.text = folder.name
        needsLayout = true
        items.change(to: WelcomeGuideIconGrid(folder.items(showsHidden: showsHidden)), animated: animated)
    }

    override func layout() {
        super.layout()
        items.frame = content.bounds
    }
}

private final class WelcomeGuideIconGrid: HostView {
    private let cells: [(icon: NSImageView, name: HostLabel)]
    private static let columns = 4
    private static let side: CGFloat = 56

    init(_ items: [WelcomeGuideScene.Folder.Item]) {
        cells = items.map { item in
            let icon = NSImageView(image: item.icon)
            icon.imageScaling = .scaleProportionallyUpOrDown
            let name = HostLabel(item.name, style: HostStyle.Settings.Font.bodySm)
            for view in [icon, name] as [NSView] { view.alphaValue = item.isHidden ? 0.5 : 1 }
            return (icon, name)
        }
        super.init()
        for cell in cells {
            addSubview(cell.icon)
            addSubview(cell.name)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s3
        let width = (bounds.width - 2 * inset) / CGFloat(Self.columns)
        for (index, cell) in cells.enumerated() {
            let x = inset + CGFloat(index % Self.columns) * width
            let y = HostStyle.Settings.Space.s4 + CGFloat(index / Self.columns) * (Self.side + 44)
            cell.icon.frame = NSRect(x: pixelRounded(x + (width - Self.side) / 2), y: y, width: Self.side, height: Self.side)
            let size = cell.name.intrinsicContentSize
            cell.name.frame = NSRect(x: pixelRounded(x + (width - size.width) / 2), y: y + Self.side + HostStyle.Settings.Space.s1,
                                     width: size.width, height: size.height)
        }
    }
}

/// A code editor's window with the Open panel over it.
private final class WelcomeGuideEditorWindow: WelcomeGuideDrawnWindow {
    let panel = WelcomeGuideOpenPanel()
    private let code = WelcomeGuideTextLines([
        (0, 120, true), (18, 210, false), (18, 164, false), (36, 190, true), (36, 142, false), (18, 84, false), (0, 40, true),
        (0, 0, false), (0, 150, true), (18, 232, false), (18, 118, false), (36, 176, true), (36, 204, false), (18, 66, false), (0, 40, true),
        (0, 0, false), (0, 132, true), (18, 188, false), (18, 220, false), (0, 40, true)
    ])

    override init() {
        super.init()
        title.text = WelcomeGuideLesson.FrontApp.codeEditor.name
        content.addSubview(code)
        content.addSubview(panel)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        code.frame = NSRect(origin: CGPoint(x: HostStyle.Settings.Space.s5, y: HostStyle.Settings.Space.s2), size: code.intrinsicContentSize)
        let size = NSSize(width: pixelRounded(content.bounds.width * 0.8), height: panel.intrinsicContentSize.height)
        panel.frame = NSRect(x: pixelRounded((content.bounds.width - size.width) / 2),
                             y: pixelRounded((content.bounds.height - size.height) / 2), width: size.width, height: size.height)
    }
}

private final class WelcomeGuideOpenPanel: HostView {
    private let location = WelcomeGuidePanelButton(title: "", icon: .folder)
    private let cancel = WelcomeGuidePanelButton(title: localized("Cancel"))
    private let open = WelcomeGuidePanelButton(title: localized("Open"), prominent: true)
    private let list = WelcomeGuideCrossfade()
    private var folder: WelcomeGuideScene.Folder?
    private static let listHeight: CGFloat = 4 * WelcomeGuideFileList.rowHeight + 2 * HostStyle.Settings.Space.s1

    override init() {
        super.init()
        layer?.cornerRadius = HostStyle.Settings.Radius.lg
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.masksToBounds = false
        layer?.shadowOffset = CGSize(width: 0, height: 10)
        layer?.shadowRadius = 24
        list.layer?.cornerRadius = HostStyle.Settings.Radius.sm
        for view in [location, list, cancel, open] as [NSView] { addSubview(view) }
        show(.documents, animated: false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 380, height: 4 * HostStyle.Settings.Space.s4 + 2 * WelcomeGuidePanelButton.height + Self.listHeight)
    }

    func show(_ folder: WelcomeGuideScene.Folder, animated: Bool) {
        guard folder != self.folder else { return }
        self.folder = folder
        location.title = folder.name
        needsLayout = true
        list.change(to: WelcomeGuideFileList(folder.items(showsHidden: false)), animated: animated)
    }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.Chrome.glass(1).cgColor
        layer?.borderColor = HostStyle.Chrome.line(0.1).cgColor
        layer?.shadowColor = HostStyle.Chrome.shadow.cgColor
        layer?.shadowOpacity = effectiveAppearance.isDark ? 0.5 : 0.26
        list.layer?.backgroundColor = HostStyle.Chrome.well(0.05).cgColor
    }

    override func layout() {
        super.layout()
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: HostStyle.Settings.Radius.lg,
                                   cornerHeight: HostStyle.Settings.Radius.lg, transform: nil)
        let inset = HostStyle.Settings.Space.s4, height = WelcomeGuidePanelButton.height
        let place = location.intrinsicContentSize.width
        location.frame = NSRect(x: pixelRounded((bounds.width - place) / 2), y: inset, width: place, height: height)
        list.frame = NSRect(x: inset, y: location.frame.maxY + inset, width: bounds.width - 2 * inset, height: Self.listHeight)
        var right = bounds.width - inset
        for button in [open, cancel] {
            let width = button.intrinsicContentSize.width
            button.frame = NSRect(x: right - width, y: list.frame.maxY + inset, width: width, height: height)
            right = button.frame.minX - HostStyle.Settings.Space.s2
        }
    }
}

/// The Open panel's buttons, which only look like buttons.
private final class WelcomeGuidePanelButton: HostView {
    static let height: CGFloat = 26
    private let label: HostLabel
    private let icon: HostIconView?
    private let prominent: Bool

    var title: String {
        get { label.text }
        set {
            label.text = newValue
            needsLayout = true
        }
    }

    init(title: String, icon: LucideIcon? = nil, prominent: Bool = false) {
        self.prominent = prominent
        label = HostLabel(title, style: HostStyle.Settings.Font.bodySmMedium, color: prominent ? .white : HostStyle.Chrome.label)
        self.icon = icon.map { HostIconView($0, size: 14, color: HostStyle.accent) }
        super.init()
        layer?.cornerRadius = HostStyle.Settings.Radius.sm
        layer?.cornerCurve = .continuous
        addSubview(label)
        if let icon = self.icon { addSubview(icon) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var iconWidth: CGFloat { icon == nil ? 0 : 14 + HostStyle.Settings.Space.s1 + 2 }

    override var intrinsicContentSize: NSSize {
        NSSize(width: ceil(max(64, label.intrinsicContentSize.width + iconWidth + 2 * HostStyle.Settings.Space.s3)), height: Self.height)
    }

    override func updateLayerColors() {
        layer?.backgroundColor = (prominent ? HostStyle.accent : HostStyle.Chrome.well(0.08)).cgColor
    }

    override func layout() {
        super.layout()
        let size = label.intrinsicContentSize
        let x = pixelRounded((bounds.width - size.width - iconWidth) / 2)
        icon?.frame = NSRect(x: x, y: pixelRounded((bounds.height - 14) / 2), width: 14, height: 14)
        label.frame = NSRect(x: x + iconWidth, y: pixelRounded((bounds.height - size.height) / 2), width: size.width, height: size.height)
    }
}

private final class WelcomeGuideFileList: HostView {
    static let rowHeight: CGFloat = 26
    private let rows: [(icon: NSImageView, name: HostLabel)]

    init(_ items: [WelcomeGuideScene.Folder.Item]) {
        rows = items.map { item in
            let icon = NSImageView(image: item.icon)
            icon.imageScaling = .scaleProportionallyUpOrDown
            return (icon, HostLabel(item.name, style: HostStyle.Settings.Font.bodySm))
        }
        super.init()
        for row in rows {
            addSubview(row.icon)
            addSubview(row.name)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        for (index, row) in rows.enumerated() {
            let y = HostStyle.Settings.Space.s1 + CGFloat(index) * Self.rowHeight
            row.icon.frame = NSRect(x: HostStyle.Settings.Space.s3, y: y + (Self.rowHeight - 16) / 2, width: 16, height: 16)
            let size = row.name.intrinsicContentSize
            row.name.frame = NSRect(x: row.icon.frame.maxX + HostStyle.Settings.Space.s2, y: pixelRounded(y + (Self.rowHeight - size.height) / 2),
                                    width: size.width, height: size.height)
        }
    }
}
