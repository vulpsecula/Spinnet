import AppKit

final class PluginLibraryTabsView: PluginLibraryLayout {
    private let buttons: [PluginLibraryButton]
    private let labels: [HostLabel]
    private let capsules: [PluginLibraryCapsule]

    init(tab: PluginLibraryPresentation.Tab, select: @escaping (PluginLibraryPresentation.Tab) -> Void) {
        labels = [localized("Library"), localized("Marketplace")].map { .library($0, lines: 1) }
        capsules = labels.map { PluginLibraryCapsule([$0], padding: 0, height: 28) }
        buttons = zip([PluginLibraryPresentation.Tab.library, .marketplace], zip(labels, capsules)).map { value, content in
            PluginLibraryButton(title: content.0.text, content: content.1) { select(value) }
        }
        super.init()
        group(localized("Library or Marketplace"))
        buttons.forEach(addSubview)
        update(tab)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ tab: PluginLibraryPresentation.Tab, animated: Bool = false) {
        for index in buttons.indices {
            let selected = index == (tab == .library ? 0 : 1)
            let label = labels[index]
            label.style = HostTextStyle(size: 13, weight: selected ? .semibold : .medium)
            label.textColor = selected ? HostStyle.Chrome.label : HostStyle.Chrome.secondary
            let changed = buttons[index].selected != selected
            buttons[index].selected = selected
            let capsule = capsules[index]
            capsule.fill = { (selected ? HostStyle.Chrome.glass(1) : .clear, nil) }
            capsule.border = { selected ? HostStyle.Chrome.line(0.05) : .clear }
            capsule.shadowTint = { selected ? HostStyle.faded(HostStyle.Chrome.shadow, 0.14) : .clear }
            if animated && changed {
                capsule.animateArtworkChange()
            }
            capsule.refreshLayerColors()
            capsule.needsLayout = true
        }
    }

    override func measure(width: CGFloat) -> NSSize {
        let natural = 6 + 2 * (labels.map { $0.librarySize().width }.max() ?? 0)
        return NSSize(width: width.isFinite ? width : natural, height: 34)
    }

    override func placeContent() {
        let half = (bounds.width - 6) / 2
        for index in buttons.indices {
            place(buttons[index], x: 3 + half * CGFloat(index), y: 3, width: half, height: 28)
        }
    }

    override func updateLayerColors() {
        layer?.cornerRadius = 17
        layer?.backgroundColor = HostStyle.Chrome.well(0.07).cgColor
    }
}
