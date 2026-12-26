import AppKit
import Combine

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

    /// The model is never read while it is changing (willSet): each change only
    /// marks this view, and applyModelState() runs once for the batch.
    func observe<Model: ObservableObject>(_ model: Model)
        where Model.ObjectWillChangePublisher == ObservableObjectPublisher {
        modelUpdates.observe(model) { [weak self] in self?.setNeedsModelUpdate() }
    }

    func setNeedsModelUpdate() {
        modelUpdates.mark(view: self) { [weak self] in self?.applyModelState() }
    }

    func applyModelState() {}

    func updateLayerColors() {}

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

    func refreshLayerColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            updateLayerColors()
        }
    }
}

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
