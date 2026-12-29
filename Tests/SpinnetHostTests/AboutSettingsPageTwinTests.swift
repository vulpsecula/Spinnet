import SpinnetTestSupport
import AppKit
import CryptoKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class AboutSettingsPageTwinTests: XCTestCase {
    private let stageSize = NSSize(width: 1036, height: 736)

    func testAboutPage() throws {
        for scale: CGFloat in [1, 1.5] {
            let fixture = try AboutPageFixture()
            let model = fixture.activation(isOfficial: false)
            let appearance = try makeGeneralPageFixture().model.appearance
            appearance.textScale = Double(scale)
            try checkAppearance("about/page/\(scale)", scale: scale) {
                let page = AboutSettingsPageView(metadata: .current, activation: model, updates: fixture.updates,
                                                openURL: { _ in true })
                return AboutTwinStage(page, size: self.stageSize)
            }
        }
    }

    func testSpinnetUpdates() throws {
        for scale: CGFloat in [1, 1.5] {
            for state in ["never-checked", "up-to-date", "available", "checking", "source"] {
                let fixture = try AboutPageFixture()
                if state != "source" { fixture.updates.start(fixture.updater, runningBuild: "1") }
                switch state {
                case "up-to-date":
                    // The relative "Last checked" text reads the real clock;
                    // a check two days back keeps it the same in both renders.
                    fixture.updater.lastCheck = Date().addingTimeInterval(-2 * 86_400)
                    fixture.updater.onEvent(.upToDate)
                case "available": fixture.updater.onEvent(.found(fixture.update))
                case "checking": fixture.updater.canCheck = false
                default: break
                }
                let stage = SettingsStageInfo(size: stageSize, soft: true)
                try checkAppearance("about/updates/\(state)/\(scale)", scale: scale, margin: 36) {
                    let card = SettingsCardView()
                    let column = GeneralSettingsStack(horizontalInset: 20, verticalInset: 2)
                    column.addRow(SpinnetUpdatesSectionView(updates: fixture.updates))
                    card.contentView.pinGeneralContent(column)
                    return AboutTwinColumn(card, stage: stage)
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
                try checkAppearance("about/activation/\(state)/\(scale)", scale: scale, margin: 36) {
                    AboutTwinColumn(ActivationSectionView(activation: activation, openURL: { _ in true }), stage: stage)
                }
            }
        }
    }
}

@MainActor
final class AboutPageFixture {
    private let suite = TestDefaults.suite("AboutPageTests")
    private let defaults: UserDefaults
    private let key = Curve25519.Signing.PrivateKey()
    let store = RecordedActivationStore()
    var now = Date(timeIntervalSince1970: 1_790_000_000)
    let purchaseURL = URL(string: "https://example.com/buy")!
    let update = SpinnetUpdate(version: "1.2.3", build: "2")
    let updater = RecordedSpinnetUpdater()
    let updates: SpinnetUpdatesModel

    init() throws {
        defaults = TestDefaults.open(suite)
        updates = SpinnetUpdatesModel(defaults: defaults)
        updates.runningVersion = "0.1"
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

    init(_ card: NSView, stage: SettingsStageInfo) {
        self.card = card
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
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var fittingSize: NSSize {
        layoutSubtreeIfNeeded()
        return card.fittingSize
    }
}
