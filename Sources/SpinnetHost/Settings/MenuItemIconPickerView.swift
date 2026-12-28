import AppKit
import SpinnetCore
import SpinnetWindowing
import UniformTypeIdentifiers

final class MenuItemIconPickerView: PluginSheetStack {
    private let well: SlotIconWell
    private let chooseButton: PluginLibraryButton
    private let onChange: (MenuItemOwnIcon?, MenuItemIconColor?) -> Void
    var offers: () -> [MenuItemIcon.Offer] = { [] }
    var askForPicture: () -> URL? = {
        let panel = HostDialogs.makeOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image, .pdf]
        panel.prompt = localized("Choose")
        return panel.runModal() == .OK ? panel.url : nil
    }
    private var icon: MenuItemOwnIcon?
    private var color: MenuItemIconColor?
    private var defaultIcon: MenuItemIcon
    private lazy var presenter = HostPopoverPresenter { [weak self] in self?.closePicker() }

    init(icon: MenuItemOwnIcon?, color: MenuItemIconColor? = nil, defaultIcon: MenuItemIcon,
         onChange: @escaping (MenuItemOwnIcon?, MenuItemIconColor?) -> Void) {
        self.icon = icon
        self.defaultIcon = defaultIcon
        self.onChange = onChange
        let side = HostStyle.Settings.Control.lg
        well = SlotIconWell(icon: defaultIcon, wellSize: side, radius: HostStyle.Settings.Radius.md,
                            side: 28, symbolSize: 22, fill: HostStyle.faded(.controlAccentColor, 0.12))
        chooseButton = PluginLibraryButton(title: localized("Choose Icon"), content: well, feedback: .quiet(radius: HostStyle.Settings.Radius.md))
        super.init([chooseButton], spacing: 0)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Menu Item Icon"))
        chooseButton.actionHandler = { [weak self] in self?.openPicker() }
        update(icon: icon, color: color, defaultIcon: defaultIcon)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(icon: MenuItemOwnIcon?, color: MenuItemIconColor?, defaultIcon: MenuItemIcon) {
        self.icon = icon
        self.color = color
        self.defaultIcon = defaultIcon
        well.icon = (icon.flatMap(MenuItemIcon.init(ownIcon:)) ?? defaultIcon).colored(color)
        invalidateSheetLayout()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { SymbolGlyphs.Store.shared.prepare() }
    }

    private func change(icon: MenuItemOwnIcon?, color: MenuItemIconColor?) {
        update(icon: icon, color: color, defaultIcon: defaultIcon)
        onChange(icon, color)
    }

    private func choosePicture() {
        closePicker()
        guard let url = askForPicture() else { return }
        do {
            guard let pictures = MenuItemIconPictures.current else { throw CocoaError(.featureUnsupported) }
            change(icon: .picture(try pictures.add(contentsOf: url)), color: color)
        } catch {
            openPicker(problem: localized("This image could not be read. Choose another."))
        }
    }

    private func openPicker(problem: String? = nil) {
        presenter.update(isShown: true, relativeTo: chooseButton, preferredEdge: .maxY) {
            let view = makePanel(problem: problem)
            let controller = NSViewController()
            controller.view = view
            controller.preferredContentSize = view.intrinsicContentSize
            return controller
        }
    }

    func makePanel(problem: String? = nil) -> MenuItemIconPanel {
        let panel = MenuItemIconPanel(
            state: MenuItemIconState(icon: icon, color: color, defaultIcon: defaultIcon, offers: offers()),
            page: problem == nil ? nil : .images, problem: problem,
            onChooseFile: { [weak self] in self?.choosePicture() },
            onChange: { [weak self] in self?.change(icon: $0, color: $1) }
        )
        let scale = hostEnvironment.textScale
        panel.updateHostEnvironment { $0.textScale = scale }
        return panel
    }

    private func closePicker() {
        presenter.update(isShown: false, relativeTo: chooseButton, preferredEdge: .maxY) {
            preconditionFailure("Closing the icon panel") // Not localized: an internal invariant
        }
    }
}
