import AppKit
import Combine
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

final class HostViewTests: XCTestCase {
    @MainActor
    func testPublishedChangesCoalesceAndApplyTheLatestStateOnTheNextTurn() {
        let model = Model()
        let view = LabelView(model)
        let window = makeWindow()
        window.contentView?.addSubview(view)
        defer { window.close() }
        runOneTurn()
        XCTAssertEqual(view.appliedTexts, ["Short"])

        model.text = "Intermediate"
        model.text = "Latest"
        XCTAssertEqual(view.appliedTexts, ["Short"])
        runOneTurn()
        XCTAssertEqual(view.appliedTexts, ["Short", "Latest"])

        model.text = "Next batch"
        runOneTurn()
        XCTAssertEqual(view.appliedTexts, ["Short", "Latest", "Next batch"])
    }

    @MainActor
    func testOneAncestorLayoutFitsTheLabelToTheNewText() {
        let model = Model()
        let view = LabelView(model)
        let window = makeWindow()
        install(view, in: window)
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        let shortFrame = view.label.frame

        let longerText = "A much longer label that needs a wider frame"
        model.text = longerText
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.label.stringValue, longerText)
        XCTAssertGreaterThan(view.label.frame.width, shortFrame.width)

        let freshView = LabelView(Model(text: longerText))
        let freshWindow = makeWindow()
        install(freshView, in: freshWindow)
        defer { freshWindow.close() }
        freshWindow.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.label.frame, freshView.label.frame)
        runOneTurn()
        XCTAssertEqual(view.appliedTexts, ["Short", longerText])
    }

    @MainActor
    func testControllerAppliesStateDuringAnAncestorLayout() {
        let model = Model()
        let controller = LabelController(model)
        let window = makeWindow()
        _ = controller.view
        runOneTurn()
        XCTAssertTrue(controller.appliedTexts.isEmpty)

        install(controller.view, in: window)
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(controller.appliedTexts, ["Short"])

        model.text = "Updated"
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(controller.appliedTexts, ["Short", "Updated"])
        runOneTurn()
        XCTAssertEqual(controller.appliedTexts, ["Short", "Updated"])
    }

    @MainActor
    func testAQueuedUpdateAndItsSubscriptionDoNotRetainTheView() {
        let model = Model()
        weak var releasedView: HostView?
        autoreleasepool {
            let view = HostView()
            view.observe(model)
            releasedView = view
            model.text = "Queued"
        }

        XCTAssertNil(releasedView)
        model.text = "After release"
        runOneTurn()
    }

    @MainActor
    func testEnvironmentUsesNearestOverrideAndNotifiesOnChangesAndMoves() {
        let root = NSView()
        let intermediate = NSView()
        root.addSubview(intermediate)
        let reader = EnvironmentReader()
        intermediate.addSubview(reader)
        XCTAssertEqual(reader.scales, [1])

        root.updateHostEnvironment {
            $0.textScale = 1.25
            $0[TestKey.self] = "Ancestor"
        }
        XCTAssertEqual(reader.scales, [1, 1.25])
        XCTAssertEqual(reader.hostEnvironment[TestKey.self], "Ancestor")

        intermediate.updateHostEnvironment { $0.textScale = 1.5 }
        XCTAssertEqual(reader.scales, [1, 1.25, 1.5])
        root.updateHostEnvironment { $0.textScale = 1.15 }
        XCTAssertEqual(reader.scales.last, 1.5)

        let other = NSView()
        other.updateHostEnvironment { $0.textScale = 1.2 }
        reader.removeFromSuperview()
        other.addSubview(reader)
        XCTAssertEqual(Array(reader.scales.suffix(2)), [1, 1.2])
        XCTAssertEqual(reader.hostEnvironment[TestKey.self], TestKey.defaultValue)

        reader.updateHostEnvironment { $0.textScale = 1.2 }
        other.updateHostEnvironment { $0.textScale = 1.1 }
        XCTAssertEqual(Array(reader.scales.suffix(2)), [1.2, 1.2])
    }

    /// A tree outside a window still hears a move that takes an override
    /// away: skipping detached moves left it at the old scale.
    @MainActor
    func testLeavingAnOverrideOutsideAWindowRestoresTheDefault() {
        let scaled = NSView()
        scaled.updateHostEnvironment { $0.textScale = 1.5 }
        let container = HostView()
        let reader = EnvironmentReader()
        container.addSubview(reader)
        scaled.addSubview(container)
        XCTAssertEqual(reader.scales.last, 1.5)

        container.removeFromSuperview()
        NSView().addSubview(container)

        XCTAssertEqual(reader.scales.last, 1)
    }

    /// Entering a window, each view hears the window's environment once.
    @MainActor
    func testEnteringAWindowTellsEachReaderTheWindowsOverride() throws {
        let window = makeWindow()
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        content.updateHostEnvironment { $0.textScale = 1.25 }
        let container = HostView()
        let reader = EnvironmentReader()
        container.addSubview(reader)

        content.addSubview(container)

        XCTAssertEqual(reader.scales.last, 1.25)
    }

    @MainActor
    func testMovingAContainerTellsTheReadersInsideIt() {
        let container = HostView()
        let reader = EnvironmentReader()
        container.addSubview(reader)
        let scaled = NSView()
        scaled.updateHostEnvironment { $0.textScale = 1.5 }

        scaled.addSubview(container)

        XCTAssertEqual(reader.scales.last, 1.5)
    }

    @MainActor
    func testAReaderInAPlainContainerSeesTheWindowsOverrideWhenItArrives() throws {
        let window = makeWindow()
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        content.updateHostEnvironment { $0.textScale = 1.5 }
        let stack = NSStackView()
        let reader = EnvironmentReader()
        stack.addArrangedSubview(reader)
        XCTAssertEqual(reader.scales.last, 1)

        content.addSubview(stack)

        XCTAssertEqual(reader.scales.last, 1.5)
    }

    @MainActor
    func testLayerColorsFollowTheWindowsEffectiveAppearance() {
        let light = NSAppearance(named: .aqua)
        let dark = NSAppearance(named: .darkAqua)
        let window = makeWindow()
        defer { window.close() }
        window.appearance = light
        let view = LayerColorView()
        window.contentView = view
        // Chrome.window is the system window background, resolved per appearance.
        func resolved(_ appearance: NSAppearance?) -> CGColor? {
            var color: CGColor?
            appearance?.performAsCurrentDrawingAppearance { color = NSColor.windowBackgroundColor.cgColor }
            return color
        }
        XCTAssertEqual(view.layer?.backgroundColor, resolved(light))

        window.appearance = dark

        XCTAssertEqual(view.layer?.backgroundColor, resolved(dark))
        XCTAssertNotEqual(resolved(light), resolved(dark))
    }

    @MainActor
    private func runOneTurn() {
        CFRunLoopRunInMode(.defaultMode, 0, true)
    }

    @MainActor
    private func makeWindow() -> NSWindow {
        _ = NSApplication.shared
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 160),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    @MainActor
    private func install(_ view: NSView, in window: NSWindow) {
        guard let content = window.contentView else { return XCTFail("Window has no content view") }
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            view.topAnchor.constraint(equalTo: content.topAnchor),
            view.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])
    }

    private final class Model: ObservableObject {
        @Published var text: String

        init(text: String = "Short") {
            self.text = text
        }
    }

    private final class LabelView: HostView {
        let label = NSTextField(labelWithString: "")
        private let model: Model
        private(set) var appliedTexts: [String] = []

        init(_ model: Model) {
            self.model = model
            super.init()
            let stack = NSStackView(views: [label])
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: leadingAnchor),
                stack.topAnchor.constraint(equalTo: topAnchor)
            ])
            observe(model)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func applyModelState() {
            label.stringValue = model.text
            appliedTexts.append(model.text)
        }
    }

    private final class LabelController: HostViewController {
        private let model: Model
        private(set) var appliedTexts: [String] = []

        init(_ model: Model) {
            self.model = model
            super.init(nibName: nil, bundle: nil)
            observe(model)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func applyModelState() {
            appliedTexts.append(model.text)
        }
    }

    private final class EnvironmentReader: HostView {
        private(set) var scales: [CGFloat] = []

        override func hostEnvironmentDidChange() {
            super.hostEnvironmentDidChange()
            scales.append(hostEnvironment.textScale)
        }
    }

    private enum TestKey: HostEnvironmentKey {
        static let defaultValue = "Default"
    }

    private final class LayerColorView: HostView {
        override func updateLayerColors() {
            layer?.backgroundColor = HostStyle.Chrome.window.cgColor
        }
    }
}
