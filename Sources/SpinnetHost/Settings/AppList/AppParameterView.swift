import AppKit
import SpinnetCore

/// The App a parameter holds, as a pop-up that opens the App list. While
/// that App is gone the row says so and the pop-up asks for another.
final class AppParameterView: PluginSheetRow {
    static let popUpWidth: CGFloat = 176

    private(set) var value: String
    let popUp: SettingsCapsulePopUpButton
    let missing: PluginStatusLineView
    private let onChange: (String) -> Void
    private(set) lazy var list = AppListPresenter(alignment: .trailing, content: { [weak self] in
        AppListContent(isChosen: { $0.url?.path == self?.path }, acceptsBundleIdentifiers: false)
    }, onChoose: { [weak self] app in
        guard let self, let path = app.url?.path, path != self.path else { return }
        self.updateValue(path)
        self.onChange(path)
    })

    init(value: String, label: String, onChange: @escaping (String) -> Void) {
        self.value = value
        self.onChange = onChange
        popUp = SettingsCapsulePopUpButton(label: label, titles: [""], selectedIndex: 0, onSelect: { _ in })
        missing = PluginStatusLineView("", color: HostStyle.Status.needsAttention)
        super.init([(missing, .remaining), (popUp, .fixed(Self.popUpWidth))], spacing: HostStyle.Settings.Space.s3)
        popUp.presents = { [weak self] in self?.list.toggle(under: $0) }
        updateValue(value)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var path: String {
        (value.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
    }

    var isShowingMissing: Bool { !missing.text.isEmpty }

    func updateValue(_ value: String) {
        self.value = value
        let isChosen = !path.isEmpty
        let exists = isChosen && HostResourceAvailability.resourceExists(kind: .application, value: value)
        let isMissing = isChosen && !exists
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        missing.text = isMissing ? localized("\(name) was deleted") : ""
        if exists {
            let app = ListedApp(at: URL(fileURLWithPath: path))
            popUp.titles = [app.name]
            popUp.icon = app.icon
        } else {
            popUp.titles = [localized("Choose App")]
            popUp.icon = nil
        }
        popUp.glyph = isMissing ? .warningCircle : nil
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}

/// A status dot and what it means, in one quiet line.
final class PluginStatusLineView: PluginSheetRow {
    private let dot: HostStatusDotView
    private let label: HostLabel

    var text: String {
        get { label.text }
        set {
            label.text = newValue
            dot.isHidden = newValue.isEmpty
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    init(_ text: String, color: NSColor) {
        dot = HostStatusDotView(color: color)
        label = HostLabel(text, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        super.init([(dot, .fixed(6)), (label, .remaining)], spacing: HostStyle.Settings.glyphGap)
        dot.isHidden = text.isEmpty
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ text: String, color: NSColor) {
        dot.color = color
        self.text = text
    }
}

/// DESIGN.md's 6-point status dot.
final class HostStatusDotView: HostView {
    var color: NSColor { didSet { refreshLayerColors() } }

    init(color: NSColor) {
        self.color = color
        super.init()
        setAccessibilityElement(false)
        layer?.cornerRadius = 3
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: 6, height: 6) }
    override func updateLayerColors() { layer?.backgroundColor = color.cgColor }
}
