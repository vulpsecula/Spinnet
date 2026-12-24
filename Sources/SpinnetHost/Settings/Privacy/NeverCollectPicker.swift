import AppKit
import SpinnetCore

/// Never collect from: the Apps' icons and the pop-up that opens the App
/// list, which ticks as the user goes and stays open.
final class NeverCollectPicker {
    let icons = AppIconStripView()
    private(set) lazy var popUp: SettingsCapsulePopUpButton = {
        let popUp = SettingsCapsulePopUpButton(label: localized("Never collect from"), titles: [""], selectedIndex: 0) { _ in }
        popUp.presents = { [weak self] in self?.list.toggle(under: $0) }
        return popUp
    }()
    private(set) lazy var list = AppListPresenter(alignment: .trailing, listHeight: 208, staysOpen: true, content: { [weak self] in
        self?.content() ?? AppListContent()
    }, onChoose: { [weak self] in self?.toggle($0) })
    private let model: ClipboardHistorySettingsModel
    private var apps: [String: ListedApp] = [:]
    private var shown: [String] = []

    init(model: ClipboardHistorySettingsModel) { self.model = model }

    /// The Apps nothing is ever collected from come first.
    private var bundleIDs: [String] {
        let always = ClipboardHistoryStore.defaultExcludedApplications.reversed()
        return always + model.excludedApplications.filter { id in !always.contains(id) }
    }

    func update() {
        let ids = bundleIDs
        guard ids != shown else { return }
        shown = ids
        icons.images = ids.prefix(4).compactMap { app($0).icon }
        popUp.titles = [ids.count == 1 ? localized("1 App") : localized("\(ids.count) Apps")]
    }

    private func app(_ id: String) -> ListedApp {
        if let app = apps[id] { return app }
        let app = ListedApp(bundleID: id)
        apps[id] = app
        return app
    }

    func content() -> AppListContent {
        let always = ClipboardHistoryStore.defaultExcludedApplications
        return AppListContent(leading: [.init(title: localized("Never collected from"), items: bundleIDs.map { id in
            let locked = always.contains(id)
            return .init(app: app(id), detail: locked ? localized("Always") : nil, mark: locked ? .locked : .chosen)
        })])
    }

    func toggle(_ app: ListedApp) {
        guard let id = app.bundleID, !ClipboardHistoryStore.defaultExcludedApplications.contains(id) else { return }
        if let excluded = model.excludedApplications.first(where: { $0.caseInsensitiveCompare(id) == .orderedSame }) {
            model.removeExcludedApplication(bundleID: excluded)
        } else {
            model.addExcludedApplication(bundleID: id)
        }
    }
}

/// App icons 20 tall and 4 apart.
final class AppIconStripView: HostView {
    private static let side: CGFloat = 20
    private var views: [NSImageView] = []

    var images: [NSImage] = [] {
        didSet {
            views.forEach { $0.removeFromSuperview() }
            views = images.map { image in
                let view = NSImageView(image: image)
                view.imageScaling = .scaleProportionallyUpOrDown
                view.setAccessibilityElement(false)
                addSubview(view)
                return view
            }
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    override init() {
        super.init()
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let count = CGFloat(images.count)
        return NSSize(width: max(0, count * Self.side + (count - 1) * HostStyle.Settings.Space.s1), height: Self.side)
    }

    override func layout() {
        super.layout()
        for (index, view) in views.enumerated() {
            view.frame = NSRect(x: CGFloat(index) * (Self.side + HostStyle.Settings.Space.s1), y: 0, width: Self.side, height: Self.side)
        }
    }
}
