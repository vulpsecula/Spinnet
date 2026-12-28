import AppKit
import SpinnetCore
import SpinnetWindowing
import UniformTypeIdentifiers

final class MenuItemIconPickerView: PluginSheetStack {
    private let well: SlotIconWell
    private let chooseButton: PluginLibraryButton
    private let onChange: (MenuItemOwnIcon?) -> Void
    var askForPicture: () -> URL? = {
        let panel = HostDialogs.makeOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image, .pdf]
        panel.prompt = localized("Choose")
        return panel.runModal() == .OK ? panel.url : nil
    }
    private var icon: MenuItemOwnIcon?
    private var defaultIcon: MenuItemIcon
    private var search = ""
    private static let fieldInset: CGFloat = 12
    private lazy var presenter = HostPopoverPresenter { [weak self] in self?.closePicker() }

    init(icon: MenuItemOwnIcon?, defaultIcon: MenuItemIcon, onChange: @escaping (MenuItemOwnIcon?) -> Void) {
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
        update(icon: icon, defaultIcon: defaultIcon)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(icon: MenuItemOwnIcon?, defaultIcon: MenuItemIcon) {
        self.icon = icon
        self.defaultIcon = defaultIcon
        well.icon = icon.flatMap(MenuItemIcon.init(ownIcon:)) ?? defaultIcon
        invalidateSheetLayout()
    }

    private func select(_ icon: MenuItemOwnIcon?) {
        update(icon: icon, defaultIcon: defaultIcon)
        onChange(icon)
        closePicker()
    }

    private func choosePicture() {
        closePicker()
        guard let url = askForPicture() else { return }
        do {
            guard let pictures = MenuItemIconPictures.current else { throw CocoaError(.featureUnsupported) }
            select(.picture(try pictures.add(contentsOf: url)))
        } catch {
            openPicker(problem: localized("This image could not be read. Choose another."))
        }
    }

    private func openPicker(problem: String? = nil) {
        presenter.update(isShown: true, relativeTo: chooseButton, preferredEdge: .maxY) {
            let view = makeSymbolPicker(problem: problem)
            let controller = NSViewController()
            controller.view = view
            controller.preferredContentSize = view.intrinsicContentSize
            return controller
        }
    }

    func makeSymbolPicker(problem: String? = nil) -> NSView {
        let view = SymbolPicker(query: search, selected: icon?.symbolName, onSearch: { [weak self] in self?.search = $0 },
                                onSelect: { [weak self] in self?.select(.symbol($0)) })
        let reset = PluginSheetButton(localized("Use Default")) { [weak self] in self?.select(nil) }
        reset.isEnabled = icon != nil
        let choose = PluginSheetButton(localized("Choose Image")) { [weak self] in self?.choosePicture() }
        let buttons = PluginSheetRow([choose, PluginSheetRow.spacer(), reset], spacing: HostStyle.Settings.Space.s2)
        let foot = PluginSheetStack([buttons], spacing: HostStyle.Settings.Space.s2, bottomInset: Self.fieldInset, fillsWidth: true)
        foot.sidePadding = (Self.fieldInset, Self.fieldInset)
        if let problem {
            let line = PluginSheetRow([
                (HostStatusDotView(color: HostStyle.Status.failed), .fixed(6)),
                (HostLabel(problem, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refused), .remaining),
            ], spacing: HostStyle.Settings.glyphGap)
            foot.replaceItems([buttons, line])
        }
        let contents = PluginSheetStack([view, foot], spacing: HostStyle.Settings.Space.s2, padding: HostStyle.Settings.Space.s2)
        let scale = hostEnvironment.textScale
        contents.updateHostEnvironment { $0.textScale = scale }
        return contents
    }

    private func closePicker() {
        presenter.update(isShown: false, relativeTo: chooseButton, preferredEdge: .maxY) {
            preconditionFailure("Closing the symbol picker") // Not localized: an internal invariant
        }
    }

    private final class SymbolPicker: PluginSheetStack {
        private let grid = PluginSheetStack(spacing: HostStyle.Settings.Space.s2, fillsWidth: true)
        private let selected: String?
        private let onSearch: (String) -> Void
        private let onSelect: (String) -> Void

        init(query: String, selected: String?, onSearch: @escaping (String) -> Void,
             onSelect: @escaping (String) -> Void) {
            self.selected = selected
            self.onSearch = onSearch
            self.onSelect = onSelect
            let field = ConfigurationTextFieldView(text: query,
                placeholder: localized("Search or type a symbol name"), onChange: { _ in })
            let scroll = SymbolScroll(document: grid)
            super.init([field, scroll], spacing: 10, padding: MenuItemIconPickerView.fieldInset, fillsWidth: true)
            field.onChange = { [weak self] in self?.showSymbols($0) }
            showSymbols(query)
            frame.size = intrinsicContentSize
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func size(forWidth width: CGFloat) -> NSSize { super.size(forWidth: 8 * 42 + 24) }

        private func showSymbols(_ query: String) {
            onSearch(query)
            let symbols = MenuItemIconPicker.symbols(matching: query)
            let rows: [NSView]
            if symbols.isEmpty {
                rows = [PluginSheetRow([PluginSheetRow.spacer(),
                    pluginSheetLabel(localized("No matching symbols"), color: .secondaryLabelColor),
                    PluginSheetRow.spacer()])]
                grid.topInset = 20
            } else {
                grid.topInset = 0
                rows = stride(from: 0, to: symbols.count, by: 8).map { offset in
                    let buttons = symbols.dropFirst(offset).prefix(8).map { name in
                        SymbolButton(name, selected: name == selected) { [onSelect] in onSelect(name) }
                    }
                    let cells = buttons.map {
                        PluginSheetRow([(PluginSheetRow.spacer(), .fixed(1)), ($0, .fixed(34)),
                                        (PluginSheetRow.spacer(), .fixed(1))], spacing: 0)
                    }
                    return PluginSheetRow(cells, spacing: HostStyle.Settings.Space.s2)
                }
            }
            grid.replaceItems(rows)
            (grid.enclosingScrollView?.contentView)?.scroll(to: .zero)
        }
    }

    private final class SymbolScroll: HostScrollView, PluginSheetMeasuring {
        private let grid: PluginSheetStack

        init(document: PluginSheetStack) {
            grid = document
            super.init(frame: .zero)
            drawsBackground = false
            installHostScroller()
            documentView = grid
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func size(forWidth width: CGFloat) -> NSSize { NSSize(width: width, height: 220) }

        override func layout() {
            super.layout()
            grid.setFrameSize(grid.size(forWidth: contentSize.width))
        }
    }

    private final class SymbolButton: PluginSheetButton {
        private let selected: Bool

        init(_ symbol: String, selected: Bool, action: @escaping () -> Void) {
            self.selected = selected
            super.init("", symbol: symbol, borderless: true, action: action)
            nameForAccessibility(symbol)
            toolTip = symbol
            wantsLayer = true
            layer?.cornerRadius = 6
            layer?.cornerCurve = .continuous
            answerPointer(.row(radius: 6))
            updateFill()
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func size(forWidth width: CGFloat) -> NSSize { NSSize(width: 34, height: 34) }

        override func hostEnvironmentDidChange() {
            super.hostEnvironmentDidChange()
            image = image?.withSymbolConfiguration(.init(pointSize: 16 * hostEnvironment.textScale, weight: .regular))
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateFill()
        }

        private func updateFill() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.backgroundColor = selected ? HostStyle.faded(.controlAccentColor, 0.25).cgColor : nil
            }
        }
    }
}
