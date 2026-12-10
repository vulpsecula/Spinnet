import AppKit
import SwiftUI
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class WelcomeGuideSheetTwinTests: XCTestCase {
    func testWelcomeStep() throws {
        for scale: CGFloat in [1, 1.5] {
            let fixture = try WelcomeGuideTwinFixture()
            try twin("WelcomeGuide-welcome-\(scale)", scale: scale) {
                fixture.appKitView()
            } swiftUI: {
                fixture.swiftUIView()
            }
        }
    }

    func testSystemPermissionsStep() throws {
        for scale: CGFloat in [1, 1.5] {
            for variant in ["both-granted", "neither-granted", "awaiting-restart"] {
                let fixture = try WelcomeGuideTwinFixture(
                    accessibilityGranted: variant == "both-granted",
                    screenRecordingGranted: variant == "both-granted",
                    screenRecordingAwaitsRestart: variant == "awaiting-restart"
                )
                fixture.advance(to: .systemPermissions)
                try twin("WelcomeGuide-permissions-\(variant)-\(scale)", scale: scale) {
                    fixture.appKitView()
                } swiftUI: {
                    fixture.swiftUIView()
                }
            }
        }
    }

    func testMenuTriggerStep() throws {
        try withStillMotion {
            for scale: CGFloat in [1, 1.5] {
                let fixture = try WelcomeGuideTwinFixture()
                fixture.advance(to: .menuTrigger)
                try compareSheet("WelcomeGuide-trigger-\(scale)", scale: scale,
                                 expectedAccessibilityDifferences: Self.openMenuAccessibilityDifferences) {
                    fixture.appKitView()
                } swiftUI: {
                    fixture.swiftUIView()
                }
            }
        }
    }

    func testOfficialPluginsStep() throws {
        for scale: CGFloat in [1, 1.5] {
            let steady = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id],
                selectedPluginIDs: [OfficialPlugin.all[1].id],
                failedPluginIDs: [OfficialPlugin.all[2].id]
            )
            steady.advance(to: .officialPlugins)
            try twin("WelcomeGuide-plugins-steady-\(scale)", scale: scale) {
                steady.appKitView()
            } swiftUI: {
                steady.swiftUIView()
            }

            let installing = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id],
                selectedPluginIDs: [OfficialPlugin.all[1].id, OfficialPlugin.all[3].id],
                downloadingPluginIDs: [OfficialPlugin.all[3].id],
                failedPluginIDs: [OfficialPlugin.all[2].id]
            )
            installing.advance(to: .officialPlugins)
            try compareSheet("WelcomeGuide-plugins-installing-\(scale)", scale: scale, masksSpinners: true) {
                installing.appKitView()
            } swiftUI: {
                installing.swiftUIView()
            }
        }
    }

    func testFinishStep() throws {
        for scale: CGFloat in [1, 1.5] {
            let starter = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id, OfficialPlugin.all[1].id],
                offersStarterMenu: true
            )
            starter.advance(to: .finish)
            starter.guide.menuStart = .starterMenu
            try twin("WelcomeGuide-finish-starter-\(scale)", scale: scale) {
                starter.appKitView()
            } swiftUI: {
                starter.swiftUIView()
            }

            let empty = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id, OfficialPlugin.all[1].id],
                offersStarterMenu: true
            )
            empty.advance(to: .finish)
            empty.guide.menuStart = .empty
            try twin("WelcomeGuide-finish-empty-\(scale)", scale: scale) {
                empty.appKitView()
            } swiftUI: {
                empty.swiftUIView()
            }

            let noStarter = try WelcomeGuideTwinFixture(offersStarterMenu: false)
            noStarter.advance(to: .finish)
            try twin("WelcomeGuide-finish-no-starter-\(scale)", scale: scale) {
                noStarter.appKitView()
            } swiftUI: {
                noStarter.swiftUIView()
            }

            let installing = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id],
                downloadingPluginIDs: [OfficialPlugin.all[1].id],
                offersStarterMenu: true
            )
            installing.advance(to: .finish)
            try twin("WelcomeGuide-finish-installing-\(scale)", scale: scale) {
                installing.appKitView()
            } swiftUI: {
                installing.swiftUIView()
            }
        }
    }

    // The reused AppKit Open Menu panel exposes native control roles, values
    // and help. All other elements in the sheet and panel must match.
    private static let openMenuAccessibilityDifferences = [
        #"Extra AXButton/AXSwitch name="Click & Drag" value="0" help="Hold, move to an item, let go.""#,
        #"Missing AXCheckBox/AXSwitch name="Click & Drag" value="0""#,
        #"Missing AXGroup name="Keyboard" actions=[Set Up]"#,
        #"Extra AXGroup name="Keyboard" value="None" help="Keyboard: None" actions=[Set Up]"#,
        #"Missing AXGroup name="Mouse" actions=[Set Up]"#,
        #"Extra AXGroup name="Mouse" value="Side Button 1" actions=[Set Up]"#,
        #"Missing AXGroup name="Trackpad" actions=[Set Up]"#,
        #"Extra AXGroup name="Trackpad" value="Off" help="Trackpad: Off" actions=[Set Up]"#,
        #"Extra AXSlider name="Hold for" value="0""#,
        #"Missing AXUnknown name="Hold for""#,
        #"Missing AXUnknown name="Mouse trigger: Side Button 1""#,
        #"Extra AXUnknown name="Mouse trigger: Side Button 1" help="Click, then press a middle or additional mouse button to use as the Menu trigger.""#
    ]

    /// Mirrors the shared twin for cases with a documented AX delta or with
    /// indeterminate spinners to compare by frame and accessibility.
    private func compareSheet<Original: View>(
        _ name: String, scale: CGFloat, margin: CGFloat = 8, masksSpinners: Bool = false,
        expectedAccessibilityDifferences: [String] = [],
        appKit: () -> NSView, @ViewBuilder swiftUI: () -> Original
    ) throws {
        let previousAppearance = NSApplication.shared.appearance
        defer { NSApp.appearance = previousAppearance }
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for attr in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: attr as NSString)
        }

        var live: (window: NSWindow, root: NSView, view: NSView)?
        for appearance: NSAppearance.Name in [.aqua, .darkAqua] {
            let mode = try XCTUnwrap(NSAppearance(named: appearance))
            NSApp.appearance = mode
            let bg = HostStyle.rgb(mode.isDark ? 0x292B30 : 0xE5EAF4)
            let nativeView = appKit()
            nativeView.updateHostEnvironment { $0.textScale = scale }
            let swiftView = NSHostingView(rootView: swiftUI()
                .padding(margin)
                .background(Color(nsColor: bg))
                .environment(\.hostTextScale, scale))

            let originalWindow = makeWindow(appearance: mode)
            defer { originalWindow.close() }
            originalWindow.contentView?.addSubview(swiftView)
            let canvas = swiftView.fittingSize
            swiftView.frame = NSRect(origin: .zero, size: canvas)
            let reference = NSSize(width: canvas.width - 2 * margin, height: canvas.height - 2 * margin)

            let candidateWindow = makeWindow(appearance: mode)
            let backdrop = TwinSheetBackdrop()
            candidateWindow.contentView?.addSubview(backdrop)
            backdrop.addSubview(nativeView)
            let measured = nativeView.fittingSize
            let delta = NSSize(width: abs(reference.width - measured.width), height: abs(reference.height - measured.height))
            let id = "\(name)/\(appearance == .aqua ? "light" : "dark")"
            XCTAssertLessThanOrEqual(delta.width, 0.5, "\(id): \(reference) vs \(measured)")
            XCTAssertLessThanOrEqual(delta.height, 0.5, "\(id): \(reference) vs \(measured)")

            swiftView.layoutSubtreeIfNeeded()
            backdrop.frame = NSRect(origin: .zero, size: canvas)
            nativeView.frame = NSRect(origin: NSPoint(x: margin, y: margin), size: reference)
            backdrop.needsDisplay = true
            backdrop.layoutSubtreeIfNeeded()

            let originalImage = try render(swiftView)
            let candidateImage = try render(backdrop)

            let originalSpinners = animatedIndicators(in: swiftView)
            let candidateSpinners = animatedIndicators(in: backdrop)
            XCTAssertEqual(originalSpinners.count, candidateSpinners.count, "\(id): spinner count")
            if masksSpinners {
                XCTAssertGreaterThan(originalSpinners.count, 0, "\(id): expected spinner")
            } else {
                XCTAssertTrue(originalSpinners.isEmpty, "\(id): unexpected spinner")
            }
            for (left, right) in zip(originalSpinners, candidateSpinners) {
                XCTAssertEqual(left.midX, right.midX, accuracy: 1, "\(id): spinner midX")
                XCTAssertEqual(left.midY, right.midY, accuracy: 1, "\(id): spinner midY")
                XCTAssertEqual(left.width, right.width, accuracy: 1, "\(id): spinner width")
                XCTAssertEqual(left.height, right.height, accuracy: 1, "\(id): spinner height")
                let rect = left.union(right).insetBy(dx: -1, dy: -1)
                mask(rect, in: originalImage)
                mask(rect, in: candidateImage)
            }

            let pixels = try BoardPixelDifference(originalImage, candidateImage)
            let metrics = String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt\n",
                                 id, delta.width, delta.height, pixels.changedRatio * 100, pixels.largestRegion)
            FileHandle.standardOutput.write(Data(metrics.utf8))
            XCTAssertTrue(pixels.passes, id)

            if let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_AX_DIR"] {
                let directory = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = id.replacingOccurrences(of: "/", with: "-")
                try accessibilityDump(of: swiftView).write(to: directory.appendingPathComponent("\(file)-swiftui.txt"),
                                                           atomically: true, encoding: .utf8)
                try accessibilityDump(of: backdrop).write(to: directory.appendingPathComponent("\(file)-appkit.txt"),
                                                          atomically: true, encoding: .utf8)
            }
            let differences = BoardAccessibilityDifference.compare(accessibilityDump(of: swiftView), accessibilityDump(of: backdrop))
            XCTAssertEqual(differences.sorted(), expectedAccessibilityDifferences.sorted(), id)

            if !pixels.passes, let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
                let directory = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let stem = id.replacingOccurrences(of: "/", with: "-")
                for (kind, bitmap) in [("swiftui", originalImage), ("appkit", candidateImage)] {
                    try bitmap.representation(using: .png, properties: [:])?
                        .write(to: directory.appendingPathComponent("\(stem)-\(kind).png"))
                }
            }

            if let live {
                defer { live.window.close(); candidateWindow.close() }
                live.window.appearance = mode
                live.root.frame = NSRect(origin: .zero, size: canvas)
                live.view.frame = NSRect(origin: NSPoint(x: margin, y: margin), size: reference)
                live.root.needsDisplay = true
                live.root.layoutSubtreeIfNeeded()
                let flippedImage = try render(live.root)
                for rect in animatedIndicators(in: live.root) + candidateSpinners {
                    mask(rect.insetBy(dx: -1, dy: -1), in: flippedImage)
                }
                let difference = try BoardPixelDifference(candidateImage, flippedImage)
                XCTAssertTrue(difference.passes, "\(name)/live-flip: \(difference.changedRatio), \(difference.largestRegion)")
            } else {
                live = (candidateWindow, backdrop, nativeView)
            }
        }
    }

    private func makeWindow(appearance: NSAppearance) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 2000, height: 1500), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = NSView()
        return window
    }

    private func animatedIndicators(in root: NSView) -> [NSRect] {
        func walk(_ view: NSView) -> [NSProgressIndicator] {
            guard !view.isHidden else { return [] }
            if let indicator = view as? NSProgressIndicator, indicator.isIndeterminate { return [indicator] }
            return view.subviews.flatMap(walk)
        }
        return walk(root).map { view in
            let frame = root.convert(view.bounds, from: view)
            let y = root.isFlipped ? frame.minY : root.bounds.height - frame.maxY
            return NSRect(x: frame.minX, y: y, width: frame.width, height: frame.height)
        }.sorted { $0.minY < $1.minY }
    }

    private func mask(_ points: NSRect, in image: NSBitmapImageRep) {
        let scale = CGFloat(image.pixelsWide) / image.size.width
        let rect = points.applying(.init(scaleX: scale, y: scale)).integral
        let clipped = rect.intersection(NSRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh))
        guard !clipped.isEmpty else { return }
        var channels = Array(repeating: UInt(0), count: image.samplesPerPixel)
        for y in Int(clipped.minY)..<Int(clipped.maxY) {
            for x in Int(clipped.minX)..<Int(clipped.maxX) {
                image.setPixel(&channels, atX: x, y: y)
            }
        }
    }

    private func withStillMotion(_ body: () throws -> Void) rethrows {
        let key = HostStyle.reduceMotionDefaultsKey
        let previous = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.set(true, forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        try body()
    }
}

@MainActor
private final class WelcomeGuideTwinFixture {
    let defaults: UserDefaults
    let suiteName: String
    let guide: WelcomeGuideModel
    let officialPlugins: OfficialPluginInstallModel
    let privacy: PrivacyPermissionsModel
    let trigger: MenuTriggerModel
    let offersStarterMenu: Bool

    init(
        accessibilityGranted: Bool = false,
        screenRecordingGranted: Bool = false,
        screenRecordingAwaitsRestart: Bool = false,
        installedPluginIDs: Set<PluginID> = [],
        selectedPluginIDs: Set<PluginID>? = nil,
        downloadingPluginIDs: Set<PluginID> = [],
        failedPluginIDs: Set<PluginID> = [],
        offersStarterMenu: Bool = true
    ) throws {
        suiteName = "WelcomeGuideTwin.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        self.offersStarterMenu = offersStarterMenu

        guide = WelcomeGuideModel(defaults: defaults, hasInstalledPlugins: { !installedPluginIDs.isEmpty })
        guide.open()

        officialPlugins = OfficialPluginInstallModel(
            isInstalled: { installedPluginIDs.contains($0) },
            review: { _ in preconditionFailure("Not used in twin fixture") },
            install: { _ in preconditionFailure("Not used in twin fixture") }
        )
        if let selectedPluginIDs {
            for plugin in officialPlugins.plugins {
                officialPlugins.setSelected(selectedPluginIDs.contains(plugin.id), for: plugin.id)
            }
        }
        officialPlugins.runInBackground = { $0() }
        officialPlugins.deliver = { $0() }
        officialPlugins.lookUpRelease = { _ in PluginReleaseLookup(offer: nil, refusals: []) }
        for id in failedPluginIDs {
            officialPlugins.retry(id)
        }
        officialPlugins.runInBackground = { _ in }
        for id in downloadingPluginIDs {
            officialPlugins.retry(id)
        }
        guide.hasInstallsUnderWay = { [weak officialPlugins] in officialPlugins?.hasInstallsUnderWay ?? false }

        privacy = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(),
            manifests: { [] },
            accessibilityPermissionCheck: { accessibilityGranted },
            accessibilityPermissionRequest: {},
            defaults: defaults,
            screenRecordingPermissionCheck: { screenRecordingGranted },
            screenRecordingPermissionRequest: { false },
            backgroundOperationsCheck: { .notEnabled }
        )
        if screenRecordingAwaitsRestart {
            privacy.canRelaunch = true
            privacy.requestScreenRecordingPermission()
        }

        trigger = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] },
                                   trackpadConflictCheck: { _ in [] })
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func advance(to step: WelcomeGuideStep) {
        while guide.step != step { guide.next() }
    }

    func appKitView() -> NSView {
        WelcomeGuideSheetViewController(
            guide: guide, officialPlugins: officialPlugins, privacy: privacy, trigger: trigger,
            openURL: { _ in false }, openAccessibilitySettings: {},
            offersStarterMenu: { [offersStarterMenu] in offersStarterMenu },
            continueGuide: {}
        ).view
    }

    @ViewBuilder
    func swiftUIView() -> some View {
        WelcomeGuideSheet(
            guide: guide, officialPlugins: officialPlugins, privacy: privacy,
            openURL: { _ in false },
            triggerControls: OpenMenuPanel(
                trigger: trigger, privacy: privacy, onMouseCaptureChanged: nil,
                openAccessibilitySettings: {}
            )
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(SwiftUIHostStyle.Chrome.glass(1)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(SwiftUIHostStyle.Chrome.line(0.08), lineWidth: 0.5))
            .frame(maxWidth: .infinity),
            offersStarterMenu: { [offersStarterMenu] in offersStarterMenu },
            continueGuide: {}
        )
        .hostFont(size: 13)
    }
}

private final class TwinSheetBackdrop: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        HostStyle.rgb(effectiveAppearance.isDark ? 0x292B30 : 0xE5EAF4).setFill()
        bounds.fill()
    }
}
