import AppKit
import XCTest
@testable import SpinnetHost

@MainActor
final class SettingsPageKitTwinTests: XCTestCase {
    private let stageSize = NSSize(width: 600, height: 400)
    private let scales: [CGFloat] = [1, 1.5]
    private let options = ["System", "Match the current application"]

    func testStage() throws {
        try withFrozenStage {
            for soft in [false, true] {
                try checkAppearance("settings-stage/soft=\(soft)") {
                    let stage = SettingsStageView(soft: soft)
                    return fixedStageCanvas { $0.addSubview(stage); stage.frame = $0.bounds }
                }
            }
        }
    }

    func testStageGlassAtDifferentPositions() throws {
        try withFrozenStage {
            for (name, origin, soft) in [
                ("upper-left", CGPoint(x: 45, y: 38), false),
                ("lower-right", CGPoint(x: 344, y: 242), true)
            ] {
                try checkAppearance("stage-glass/\(name)") {
                    fixedStageCanvas { canvas in
                        let stage = installStage(in: canvas, soft: soft)
                        let glass = cardGlass()
                        stage.addSubview(glass)
                        glass.frame = CGRect(origin: origin, size: CGSize(width: 208, height: 88))
                    }
                }
            }
        }
    }

    func testStageGlassInScrolledContent() throws {
        try withFrozenStage {
            try checkAppearance("stage-glass/scrolled") {
                fixedStageCanvas { canvas in
                    let stage = installStage(in: canvas, soft: false)
                    let scroll = NSScrollView(frame: NSRect(x: 212, y: 120, width: 208, height: 180))
                    scroll.drawsBackground = false
                    let document = HostView()
                    document.frame = NSRect(x: 0, y: 0, width: 208, height: 320)
                    scroll.documentView = document
                    let glass = cardGlass()
                    document.addSubview(glass)
                    glass.frame = NSRect(x: 0, y: 200, width: 208, height: 88)
                    stage.addSubview(scroll)
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: 140))
                }
            }
        }
    }

    func testStageGlassBesideStage() throws {
        try withFrozenStage {
            let stageOrigin = CGPoint(x: 64, y: 42)
            let panel = CGRect(x: 44, y: 180, width: 208, height: 88)
            try checkAppearance("stage-glass/beside-stage") {
                fixedStageCanvas(size: NSSize(width: 680, height: 460)) { canvas in
                    _ = installStage(in: canvas, soft: true, origin: stageOrigin)
                    let glass = StageGlassView(cornerRadius: 22, veil: 0.86, blur: 30)
                    canvas.addSubview(glass)
                    glass.frame = panel
                }
            }
        }
    }

    func testCardWithRowsAndDivider() throws {
        for scale in scales {
            try checkAppearance("settings-card/scale=\(scale)", width: 360, scale: scale, margin: 36) {
                let card = SettingsCardView()
                card.updateHostEnvironment {
                    $0.settingsStage = SettingsStageInfo(size: stageSize, soft: true)
                    $0.settingsStageSpace = card
                }
                let first = SettingsCardRowView(title: "Appearance", detail: "Choose a colour scheme.", control: picker())
                let second = SettingsCardRowView(title: "Text Size", control: SettingsStatusPill(text: "Standard"))
                let divider = SettingsRowDividerView()
                for view in [first, divider, second] {
                    view.translatesAutoresizingMaskIntoConstraints = false
                    card.contentView.addSubview(view)
                    NSLayoutConstraint.activate([
                        view.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor),
                        view.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor)
                    ])
                }
                NSLayoutConstraint.activate([
                    first.topAnchor.constraint(equalTo: card.contentView.topAnchor),
                    divider.topAnchor.constraint(equalTo: first.bottomAnchor),
                    second.topAnchor.constraint(equalTo: divider.bottomAnchor),
                    second.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor)
                ])
                return card
            }
        }
    }

    func testRowText() throws {
        for scale in scales {
            for (name, detail, width): (String, String?, CGFloat?) in [
                ("title", nil, nil),
                ("detail", "Show the Host when you log in.", nil),
                ("wrapped", "Spinnet can check for Plugin Updates in the background while the Host is running.", 240)
            ] {
                try checkAppearance("settings-row-text/\(name)/scale=\(scale)", width: width, scale: scale) {
                    SettingsRowTextView(title: "Launch at Login", detail: detail)
                }
            }
        }
    }

    func testCardRowWithPopUp() throws {
        for scale in scales {
            try checkAppearance("settings-card-row/scale=\(scale)", width: 340, scale: scale) {
                SettingsCardRowView(title: "Appearance", detail: "Choose a colour scheme.", control: picker())
            }
        }
    }

    func testDivider() throws {
        try checkAppearance("settings-row-divider", width: 208) {
            SettingsRowDividerView()
        }
    }

    func testSectionLabels() throws {
        for scale in scales {
            try checkAppearance("panel-section-label/tertiary/scale=\(scale)", scale: scale) {
                HostLabel.panelSectionLabel("Plugin Storage")
            }
            try checkAppearance("panel-section-label/refused/scale=\(scale)", scale: scale) {
                HostLabel.panelSectionLabel("Refused Plugins", color: HostStyle.Chrome.refused)
            }
            try checkAppearance("settings-section-label/scale=\(scale)", scale: scale) {
                SettingsSectionLabelView(title: "General Settings")
            }
        }
    }

    func testStatusPills() throws {
        let tones: [(String, SettingsStatusPill.Tone)] = [
            ("Standard", .neutral), ("Granted", .good), ("Needs Attention", .attention)
        ]
        for scale in scales {
            for (title, native) in tones {
                try checkAppearance("settings-status-pill/\(native)/scale=\(scale)", scale: scale) {
                    SettingsStatusPill(text: title, tone: native)
                }
            }
        }
    }

    func testCapsulePopUp() throws {
        for scale in scales {
            for (name, index, shown, enabled): (String, Int, String?, Bool) in [
                ("short", 0, nil, true), ("long", 1, nil, true),
                ("shown-title", 0, "System (Light)", true), ("disabled", 0, nil, false)
            ] {
                try checkAppearance("settings-capsule-pop-up/\(name)/scale=\(scale)", scale: scale) {
                    let button = picker(index: index)
                    if let shown { button.shownTitle = { _ in shown } }
                    button.isEnabled = enabled
                    return button
                }
            }
        }
    }

    private func picker(index: Int = 0) -> SettingsCapsulePopUpButton {
        SettingsCapsulePopUpButton(label: "Colour Scheme", titles: options, selectedIndex: index, onSelect: { _ in })
    }


    private func withFrozenStage(_ body: () throws -> Void) rethrows {
        let wasFrozen = FlowingStageLayerView.isFrozen
        FlowingStageLayerView.isFrozen = true
        defer { FlowingStageLayerView.isFrozen = wasFrozen }
        try body()
    }

    private func cardGlass() -> StageGlassView {
        StageGlassView(cornerRadius: 18, veil: 0.74, blur: 30, saturation: 1.7)
    }


    private func fixedStageCanvas(size: NSSize? = nil, configure: (NSView) -> Void) -> NSView {
        let size = size ?? stageSize
        let canvas = StageTwinCanvas(frame: NSRect(origin: .zero, size: size))
        configure(canvas)
        return canvas
    }

    private func installStage(in canvas: NSView, soft: Bool, origin: CGPoint = .zero) -> SettingsStageView {
        let stage = SettingsStageView(soft: soft)
        canvas.addSubview(stage)
        stage.frame = CGRect(origin: origin, size: stageSize)
        canvas.updateHostEnvironment {
            $0.settingsStage = SettingsStageInfo(size: stageSize, soft: soft)
            $0.settingsStageSpace = stage
        }
        return stage
    }
}

private final class StageTwinCanvas: NSView {
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { frame.size }
}
