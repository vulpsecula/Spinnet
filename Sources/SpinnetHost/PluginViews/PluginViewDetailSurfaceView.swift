import AppKit
import SpinnetCore

final class PluginViewDetailSurfaceView: PageLayoutView {
    private var sections: [PluginViewDetailSectionView] = []
    private var hairlines: [PluginViewDetailHairlineView] = []

    override init() {
        super.init()
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The sections sit on the View's content region, separated only by
    /// hairlines: no card of their own inside it.
    override func updateLayerColors() {
        layer?.backgroundColor = nil
    }

    func update(sections specs: [PluginViewSection], model: PluginViewModel) {
        let existingByID = Dictionary(uniqueKeysWithValues: sections.map { ($0.sectionID, $0) })
        var nextSections: [PluginViewDetailSectionView] = []
        var kept = Set<String>()
        for (index, spec) in specs.enumerated() {
            let view = existingByID[spec.id] ?? PluginViewDetailSectionView(sectionID: spec.id)
            view.update(section: spec, at: index, content: model.content(of: spec)) { [weak model] in
                model?.copy(spec)
            }
            nextSections.append(view)
            kept.insert(spec.id)
        }
        for old in sections where !kept.contains(old.sectionID) { old.removeFromSuperview() }
        sections = nextSections

        let neededHairlines = max(0, sections.count - 1)
        while hairlines.count < neededHairlines {
            let line = PluginViewDetailHairlineView()
            hairlines.append(line)
            addSubview(line)
        }
        while hairlines.count > neededHairlines {
            hairlines.removeLast().removeFromSuperview()
        }
        for section in sections where section.superview !== self { addSubview(section) }
        setAccessibilityChildren(sections)
        invalidatePageLayout()
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        NSSize(width: width, height: arrange(width: width, placing: false))
    }

    override func layout() {
        _ = arrange(width: bounds.width, placing: true)
        super.layout()
    }

    private func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        var y: CGFloat = 0
        for (index, section) in sections.enumerated() {
            if index > 0 {
                let hairline = hairlines[index - 1]
                if placing { place(hairline, y: y, size: NSSize(width: width, height: 0.5)) }
                y += 0.5
            }
            let size = section.size(forWidth: width)
            if placing { place(section, y: y, size: size) }
            y += size.height
        }
        return y
    }
}
