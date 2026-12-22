import AppKit
import SpinnetCore

final class EndpointConsentBoxView: PluginSheetStack {
    private let disclosure = pluginSheetLabel("", .caption)
    private let check = PluginSheetCheckBox("", isConsent: true)

    init(consent: HTTPSEndpointConsent, allowed: Bool, onChange: @escaping (Bool) -> Void) {
        super.init([
            PluginSheetSymbolLabel(localized("New network host"), symbol: "network", typography: .subheadlineEmphasis),
            disclosure, check
        ], spacing: HostStyle.Settings.Space.s2, padding: HostStyle.Settings.Space.s3, fill: HostStyle.faded(.systemOrange, 0.12), radius: 8)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("New network host consent"))
        check.onChange = onChange
        update(consent: consent, allowed: allowed)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(consent: HTTPSEndpointConsent, allowed: Bool) {
        disclosure.attributedText = NSAttributedString(string: consent.disclosure,
                                                       attributes: [.font: PluginSheetTypography.caption.font])
        check.title = localized("Allow \(consent.manifest.name) to contact \(consent.newHosts.joined(separator: ", "))")
        check.state = allowed ? .on : .off
        invalidateSheetLayout()
    }
}
