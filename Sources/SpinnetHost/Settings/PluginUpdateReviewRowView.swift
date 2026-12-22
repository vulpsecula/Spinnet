import AppKit

final class PluginUpdateReviewRowView: PluginLibraryLayout {
    private let stack = PluginLibraryStack()

    init(item: PluginUpdatesModel.Confirmation.Item) {
        let review = item.offer.review
        let manifest = item.offer.manifest
        var rows: [NSView] = [HostLabel.librarySystem(
            localized("\(item.installed.name) · \(item.installedVersion) → \(manifest.version)"), size: 13, weight: .bold)]
        if !review.requestedAccess.isEmpty {
            rows.append(HostLabel.librarySystem(localized("Review this access in Plugin Settings after updating."), size: 11))
            rows += review.requestedAccess.map {
                Self.symbolLabel($0.localizedTitle, symbol: "checkmark.shield", size: 13)
            }
        }
        rows += review.unmetPrerequisites.map {
            Self.symbolLabel($0.localizedInstallationNote, symbol: "exclamationmark.circle", size: 12, color: .secondaryLabelColor)
        }
        super.init()
        stack.setViews(rows, spacing: HostStyle.Settings.Space.s2)
        addSubview(stack)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { stack.measure(width: width) }
    override func placeContent() { stack.frame = bounds }

    static func symbolLabel(_ text: String, symbol: String, size: CGFloat, color: NSColor = .labelColor) -> NSView {
        let label = GeneralSettingsSymbolLabel(font: .systemFont(ofSize: size), color: color, spacing: 8)
        label.combineAccessibility = true
        label.setText(text, symbol: symbol)
        return label
    }
}
