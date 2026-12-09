import AppKit
import CryptoKit
import SpinnetCore
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class AboutSettingsPageTwinTests: XCTestCase {
    private let stageSize = NSSize(width: 1036, height: 736)

    func testAboutPage() throws {
        for scale: CGFloat in [1, 1.5] {
            let fixture = try AboutPageFixture()
            let model = fixture.activation(isOfficial: false)
            let releases = fixture.releases
            releases.isDevelopmentBuild = true
            let appearance = try makeGeneralPageFixture().model.appearance
            appearance.textScale = Double(scale)
            try twin("about/page/\(scale)", scale: scale) {
                let page = AboutSettingsPageView(metadata: .current, activation: model, releases: releases,
                                                openURL: { _ in true })
                return AboutTwinStage(page, size: self.stageSize)
            } swiftUI: {
                AboutTwinPageHost(appearance: appearance, activation: model, releases: releases)
                    .frame(width: self.stageSize.width, height: self.stageSize.height)
            }
        }
    }

    func testReleaseChecks() throws {
        for scale: CGFloat in [1, 1.5] {
            for state in ["checking", "up-to-date", "available", "failed", "never-checked", "development"] {
                let fixture = try AboutPageFixture()
                let releases = fixture.releases
                switch state {
                case "checking":
                    releases.checkRelease = { .upToDate(latest: nil) }
                    releases.runInBackground = { _, _ in }
                    releases.checkNow()
                case "up-to-date":
                    // The relative "Last checked" text reads the real clock;
                    // a check two days back keeps it the same in both renders.
                    let checked = Date().addingTimeInterval(-2 * 86_400)
                    releases.now = { checked }
                    releases.checkRelease = { .upToDate(latest: "0.1") }
                    releases.checkNow()
                case "available":
                    releases.checkRelease = { .newer(fixture.release) }
                    releases.checkNow()
                case "failed":
                    releases.checkRelease = { throw SpinnetReleaseCheckError.offline }
                    releases.checkNow()
                case "development": releases.isDevelopmentBuild = true
                default: break
                }
                let stage = SettingsStageInfo(size: stageSize, soft: true)
                try twin("about/releases/\(state)/\(scale)", scale: scale, margin: 36) {
                    let card = SettingsCardView()
                    let column = GeneralSettingsStack(horizontalInset: 20, verticalInset: 2)
                    column.addRow(SpinnetReleaseChecksSectionView(releases: releases))
                    card.contentView.pinGeneralContent(column)
                    return AboutTwinColumn(card, stage: stage, masksSpinner: state == "checking")
                } swiftUI: {
                    AboutTwinReference {
                        SpinnetReleaseChecksSection(releases: releases)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 2)
                            .settingsCard()
                            .overlay(alignment: .bottomLeading) {
                                if state == "checking" {
                                    Color(nsColor: HostStyle.rgb(0x808080))
                                        .frame(width: 16, height: 16)
                                        .padding(.leading, 21)
                                        .padding(.bottom, 20)
                                        .accessibilityHidden(true)
                                }
                            }
                            .environment(\.settingsStage, stage)
                            .coordinateSpace(name: StageGlass.space)
                    }
                }
            }
        }
    }

    func testActivationCard() throws {
        for scale: CGFloat in [1, 1.5] {
            for state in ["trial", "three-lines", "error", "activated", "no-purchase-url"] {
                let fixture = try AboutPageFixture()
                let activation = fixture.activation(purchaseURL: state == "no-purchase-url" ? nil : fixture.purchaseURL)
                switch state {
                case "three-lines":
                    activation.codeDraft = "SPN1-" + String(repeating: "ABCD-", count: 21)
                case "error":
                    activation.codeDraft = "SPN1-invalid"
                    XCTAssertFalse(activation.activate())
                case "activated":
                    activation.codeDraft = try fixture.validCode()
                    XCTAssertTrue(activation.activate())
                default: break
                }
                let stage = SettingsStageInfo(size: stageSize, soft: true)
                try twin("about/activation/\(state)/\(scale)", scale: scale, margin: 36) {
                    AboutTwinColumn(ActivationSectionView(activation: activation, openURL: { _ in true }), stage: stage)
                } swiftUI: {
                    AboutTwinReference {
                        ActivationSection(activation: activation, openURL: { _ in true })
                            .environment(\.settingsStage, stage)
                            .coordinateSpace(name: StageGlass.space)
                    }
                }
            }
        }
    }
}

@MainActor
final class AboutPageFixture {
    private let suite = "AboutPageTests.\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let key = Curve25519.Signing.PrivateKey()
    let store = RecordedActivationStore()
    var now = Date(timeIntervalSince1970: 1_790_000_000)
    let purchaseURL = URL(string: "https://example.com/buy")!
    let release = SpinnetRelease(version: "1.2.3", page: URL(string: "https://example.com/release")!)
    let releases: SpinnetReleaseChecksModel

    init() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        releases = SpinnetReleaseChecksModel(defaults: defaults)
        releases.runningVersion = "0.1"
        releases.isDevelopmentBuild = false
        releases.runInBackground = { _, work in work() }
        releases.deliver = { $0() }
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    func activation(isOfficial: Bool = true, purchaseURL: URL? = nil) -> ActivationModel {
        ActivationModel(isOfficialBuild: isOfficial, store: store, defaults: defaults,
                        verifier: ActivationCodeVerifier(trustedKeys: [key.publicKey]),
                        purchaseURL: purchaseURL, now: { [unowned self] in self.now })
    }

    func validCode() throws -> String {
        try ActivationCodeSigner(privateKey: key).sign(serial: 0x1234, issued: now, edition: .lifetime)
    }
}

private struct AboutTwinPageHost: NSViewRepresentable {
    let appearance: MenuAppearanceModel
    let activation: ActivationModel
    let releases: SpinnetReleaseChecksModel

    func makeNSView(context: Context) -> NSView {
        makeSettingsPageHost(appearance: appearance, soft: true, page: .about) {
            AboutSettingsView(metadata: .current, activation: activation, releases: releases, openURL: { _ in true })
        }
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

private final class AboutTwinStage: HostView {
    private let size: NSSize

    init(_ page: NSView, size: NSSize) {
        self.size = size
        super.init()
        pinGeneralContent(page)
        updateHostEnvironment {
            $0.settingsStage = SettingsStageInfo(size: size, soft: true)
            $0.settingsStageSpace = self
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override var intrinsicContentSize: NSSize { size }
}

private final class AboutTwinColumn: HostView {
    private let card: NSView
    private let spinnerMask: SpinnerPixelMask?

    init(_ card: NSView, stage: SettingsStageInfo, masksSpinner: Bool = false) {
        self.card = card
        spinnerMask = masksSpinner ? SpinnerPixelMask() : nil
        super.init()
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.widthAnchor.constraint(equalToConstant: 640)
        ])
        updateHostEnvironment {
            $0.settingsStage = stage
            $0.settingsStageSpace = self
        }
        if let spinnerMask { addSubview(spinnerMask) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        spinnerMask?.frame = NSRect(x: 21, y: pixelRounded(card.frame.height - 36), width: 16, height: 16)
    }

    override var fittingSize: NSSize {
        layoutSubtreeIfNeeded()
        return card.fittingSize
    }
}

/// Standalone SwiftUI hosting exposes backing controls alongside its own
/// Toggle and ProgressView accessibility elements. Compare the views' own
/// elements, which carry the switch name and the indeterminate state.
private struct AboutTwinReference<Content: View>: NSViewRepresentable {
    @ViewBuilder let content: () -> Content
    @Environment(\.hostTextScale) private var scale

    func makeNSView(context: Context) -> NSView {
        AboutTwinHostingView(rootView: content()
            .hostFont(size: 13)
            .environment(\.hostTextScale, scale)
            .frame(width: 640, alignment: .topLeading))
    }

    func updateNSView(_ view: NSView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        nsView.fittingSize
    }
}

private final class AboutTwinHostingView<Content: View>: NSHostingView<Content> {
    override func accessibilityChildren() -> [Any]? {
        super.accessibilityChildren()?.filter { !($0 is NSSwitch) && !($0 is NSProgressIndicator) }
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        let value = super.accessibilityAttributeValue(attribute)
        return attribute == .children ? (value as? [Any])?.filter { !($0 is NSSwitch) && !($0 is NSProgressIndicator) } : value
    }
}

/// The indeterminate animation can be on a different frame in each twin.
private final class SpinnerPixelMask: HostView {
    override func draw(_ dirtyRect: NSRect) {
        HostStyle.rgb(0x808080).setFill()
        bounds.fill()
    }
}
