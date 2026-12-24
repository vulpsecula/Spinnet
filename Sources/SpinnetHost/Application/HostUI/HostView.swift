import AppKit
import Combine

/// The base of every Host view drawn in AppKit: flipped (y grows downward,
/// as the boards measure), layer-backed, reading the environment and
/// redrawing from models.
class HostView: NSView, HostEnvironmentReading {
    private let modelUpdates = HostModelUpdates()
    private var hasEnteredWindow = false
    private weak var windowBeforeMove: NSWindow?
    fileprivate var onFirstWindow: (() -> Void)?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    /// Redraws from `model`: each change marks this view out of date (the
    /// model is never read while it is changing, in willSet), and
    /// applyModelState() then runs once for the whole batch.
    func observe<Model: ObservableObject>(_ model: Model)
        where Model.ObjectWillChangePublisher == ObservableObjectPublisher {
        modelUpdates.observe(model) { [weak self] in self?.setNeedsModelUpdate() }
    }

    /// Marks this view out of date, as a model change does.
    func setNeedsModelUpdate() {
        modelUpdates.mark(view: self) { [weak self] in self?.applyModelState() }
    }

    /// Override: read the models and environment and set subviews, text and
    /// constraints. Runs once when the view is first in a window, then once
    /// per batch of changes.
    func applyModelState() {}

    /// Override: set layer colours (CGColor) here. Runs under this view's
    /// effective appearance, at first display and whenever it changes.
    func updateLayerColors() {}

    /// Default: setNeedsModelUpdate().
    func hostEnvironmentDidChange() { setNeedsModelUpdate() }

    override func viewWillMove(toSuperview newSuperview: NSView?) {
        super.viewWillMove(toSuperview: newSuperview)
        windowBeforeMove = window
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        // The readers inside moved with this view, and only it is told. A
        // subtree entering a window hears it view by view in
        // viewDidMoveToWindow(), so it is not walked twice.
        if let window, window !== windowBeforeMove { return }
        notifyHostEnvironmentReaders()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        // Every view of a subtree entering a window hears of it, so a reader
        // inside a plain container still sees the window's overrides.
        hostEnvironmentDidChange()
        guard !hasEnteredWindow else { return }
        hasEnteredWindow = true
        refreshLayerColors()
        setNeedsModelUpdate()
        onFirstWindow?()
        onFirstWindow = nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshLayerColors()
    }

    /// Layouts that round to the pixel grid follow the screen this view is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func updateConstraints() {
        modelUpdates.flush(applyModelState)
        super.updateConstraints()
    }

    override func layout() {
        modelUpdates.flush(applyModelState)
        super.layout()
    }

    /// Runs updateLayerColors() now, under this view's effective appearance.
    /// Call it when the colours depend on state that changed.
    func refreshLayerColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            updateLayerColors()
        }
    }
}

/// The same contract for a view controller; its view is a HostView.
class HostViewController: NSViewController {
    private let modelUpdates = HostModelUpdates()

    override func loadView() {
        view = HostView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let hostView = view as? HostView, hostView.window == nil {
            hostView.onFirstWindow = { [weak self] in self?.setNeedsModelUpdate() }
        } else {
            setNeedsModelUpdate()
        }
    }

    func observe<Model: ObservableObject>(_ model: Model)
        where Model.ObjectWillChangePublisher == ObservableObjectPublisher {
        modelUpdates.observe(model) { [weak self] in self?.setNeedsModelUpdate() }
    }

    /// Calls `invalidate` instead for each change of `model`, before the
    /// change is made: mark something out of date there, and read later.
    final func observe<Model: ObservableObject>(_ model: Model, invalidate: @escaping @MainActor () -> Void)
        where Model.ObjectWillChangePublisher == ObservableObjectPublisher {
        modelUpdates.observe(model, invalidate: invalidate)
    }

    func setNeedsModelUpdate() {
        guard isViewLoaded else { return }
        modelUpdates.mark(view: view) { [weak self] in self?.applyModelState() }
    }

    func applyModelState() {}

    override func updateViewConstraints() {
        modelUpdates.flush(applyModelState)
        super.updateViewConstraints()
    }

    override func viewWillLayout() {
        modelUpdates.flush(applyModelState)
        super.viewWillLayout()
    }
}

@MainActor
private final class HostModelUpdates {
    private var subscriptions: Set<AnyCancellable> = []
    private var isDirty = false
    private var isScheduled = false

    final func observe<Model: ObservableObject>(_ model: Model, invalidate: @escaping @MainActor () -> Void)
        where Model.ObjectWillChangePublisher == ObservableObjectPublisher {
        model.objectWillChange.sink {
            if Thread.isMainThread {
                MainActor.assumeIsolated { invalidate() }
            } else {
                DispatchQueue.main.async { invalidate() }
            }
        }.store(in: &subscriptions)
    }

    func mark(view: NSView, apply: @escaping @MainActor () -> Void) {
        isDirty = true
        view.needsUpdateConstraints = true
        view.needsLayout = true
        guard !isScheduled else { return }
        isScheduled = true
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) { [weak self] in
            MainActor.assumeIsolated {
                self?.isScheduled = false
                self?.flush(apply)
            }
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    func flush(_ apply: () -> Void) {
        guard isDirty else { return }
        isDirty = false
        apply()
    }
}

extension HostView {
    /// Repaints the layer colours when Increase Contrast or Reduce
    /// Transparency changes, for views whose colours depend on them.
    func observeDisplayOptionsForColors() {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayOptionsChangedForColors),
                                                          name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                          object: nil)
    }

    @objc private func displayOptionsChangedForColors() { refreshLayerColors() }
}

extension NSSize {
    /// What a view measured without a limit reports as its intrinsic size: a
    /// view that fills the width it is offered has none of its own. Auto
    /// Layout stops the app over an infinite one.
    var asOwnSize: NSSize {
        NSSize(width: width.isFinite ? width : NSView.noIntrinsicMetric,
               height: height.isFinite ? height : NSView.noIntrinsicMetric)
    }
}
