import AppKit
import SpinnetWindowing
import SpinnetCore

/// Windows read the Host's own Activity snapshots and do not open a Plugin.
final class TaskDetailWindows {
    private let activities: HostActivities
    private var windows: [String: TaskDetailWindow] = [:]
    var pluginIcon: (PluginID) -> NSImage? = { _ in nil }

    init(activities: HostActivities) { self.activities = activities }

    func show(_ id: String) {
        guard let activity = activities.list().first(where: { $0.id == id && $0.kind == "task" }) else { return }
        if let window = windows[id] { window.present(); return }
        let window = TaskDetailWindow(activity: activity, activities: activities, icon: pluginIcon(activity.owner))
        window.onClose = { [weak self] in self?.windows[id] = nil }
        windows[id] = window
        window.present()
    }
}

private final class TaskDetailWindow: NSWindowController, NSWindowDelegate {
    var onClose: () -> Void = {}
    private let model: TaskDetailModel

    init(activity: HostActivity, activities: HostActivities, icon: NSImage?) {
        model = TaskDetailModel(activity: activity, activities: activities)
        let window = HostWindow(contentRect: NSRect(origin: .zero, size: TaskDetailView.boardSize),
            styleMask: [.titled, .closable, .fullSizeContentView, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        super.init(window: window)
        window.title = activity.localizedName
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.setAccessibilityLabel(localized("Task details for \(activity.localizedName)"))
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentMinSize = TaskDetailView.boardSize
        window.delegate = self
        let content = TaskDetailViewController(model: model, icon: icon, close: { [weak self] in self?.close() })
        let windowActions = NSMenu()
        let minimize = NSMenuItem(title: localized("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        let zoom = NSMenuItem(title: localized("Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        minimize.target = window
        zoom.target = window
        windowActions.items = [minimize, zoom]
        content.view.menu = windowActions
        content.view.frame = window.contentView?.bounds ?? .zero
        window.contentViewController = content
        model.onRemoval = { [weak self] in self?.close() }
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func present() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) { onClose() }
}

final class TaskDetailModel: ObservableObject {
    @Published private(set) var activity: HostActivity
    var onRemoval: () -> Void = {}
    private let activities: HostActivities
    private var observation: UUID?

    init(activity: HostActivity, activities: HostActivities) {
        self.activity = activity
        self.activities = activities
        observation = activities.observeChanges { [weak self] in
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    private func refresh() {
        guard let current = activities.list().first(where: { $0.id == activity.id && $0.kind == "task" }) else {
            onRemoval(); return
        }
        if current != activity { activity = current }
    }

    func stop() { activities.stop(activity.id) }
    func clear() { activities.clearEndedTask(activity.id) }
    deinit { if let observation { activities.removeChangeObserver(observation) } }
}

final class TaskDetailViewController: HostViewController {
    private let model: TaskDetailModel
    private let detailView: TaskDetailView

    init(model: TaskDetailModel, icon: NSImage? = nil, close: @escaping () -> Void = {}) {
        self.model = model
        detailView = TaskDetailView(pluginIcon: icon, stop: { [weak model] in model?.stop() },
                                    clear: { [weak model] in model?.clear() }, close: close)
        super.init(nibName: nil, bundle: nil)
        observe(model)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        view = detailView
        applyModelState()
    }

    override func applyModelState() { detailView.update(model.activity) }
}

private final class TaskDetailView: HostView {
    static let boardSize = NSSize(width: 370, height: 420)
    private let inset = HostStyle.Settings.Space.s5
    private let gap = HostStyle.Settings.Space.s3
    private let glass = HostGlassView(glass: .panel, cornerRadius: HostStyle.Radius.panel, veil: HostStyle.hostWindowLightVeil)
    private let titleBar = HostTitleBar(title: "", closeLabel: localized("Close"))
    private let pluginIcon = NSImageView()
    private let name = HostLabel(style: HostStyle.Settings.Font.pageTitle)
    private let time = HostLabel(style: HostStyle.Settings.Font.bodySm, color: .secondaryLabelColor)
    private let stages = TaskDetailStages()
    private let notice = PluginFrameErrorBannerView()
    private let progress = PluginFrameBusyLineView()
    private let progressLabel = HostLabel(localized("Running"), style: HostStyle.Settings.Font.bodySmStrong, color: .secondaryLabelColor)
    private let truncation = HostLabel(localized("Earlier output was truncated."), style: HostStyle.Settings.Font.bodySm, color: .secondaryLabelColor)
    private let well = HostCard(padding: 0)
    private let output = PluginCommandOutputView.makeOutputView()
    private let stop: HostCapsuleButton
    private let clear: HostCapsuleButton
    private let close: HostCapsuleButton
    private var outputText = ""
    private var activity: HostActivity?
    private var ticker: (() -> Void)?

    init(pluginIcon: NSImage?, stop: @escaping () -> Void, clear: @escaping () -> Void, close: @escaping () -> Void) {
        self.stop = HostCapsuleButton(title: localized("Stop"), role: .destructiveText, action: stop)
        self.clear = HostCapsuleButton(title: localized("Clear"), action: clear)
        self.close = HostCapsuleButton(title: localized("Close"), action: close)
        super.init()
        titleBar.onClose = close
        titleBar.setAccessibilityElement(true)
        titleBar.setAccessibilityRole(.group)
        self.pluginIcon.image = pluginIcon ?? PhosphorIcon.puzzlePiece.image(size: 24)
        self.pluginIcon.contentTintColor = self.pluginIcon.image?.isTemplate == true ? HostStyle.accent : nil
        self.pluginIcon.setAccessibilityElement(false)
        self.stop.setAccessibilityHelp(localized("Stop this Host-owned activity."))
        self.clear.setAccessibilityHelp(localized("Clear this ended Task."))
        name.isSelectable = true
        time.isSelectable = true
        truncation.lineLimit = 1
        output.borderType = .noBorder
        output.scrollerStyle = .overlay
        output.drawsBackground = false
        if let transcript = output.documentView as? NSTextView {
            transcript.drawsBackground = false
            transcript.font = HostStyle.taskOutputFont
            transcript.textColor = .labelColor
            transcript.textContainerInset = NSSize(width: 7, height: 10)
        }
        well.setAccessibilityLabel(localized("Task output"))
        well.contentView.addSubview(output)
        for child in [glass, titleBar, self.pluginIcon, name, time, progress, progressLabel, notice,
                      stages, truncation, well, self.stop, self.clear, self.close] as [NSView] { addSubview(child) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        ticker?()
        ticker = window == nil ? nil : HostActivityListModel.schedule { [weak self] in self?.updateTime() }
    }

    deinit { ticker?() }

    private func updateTime() {
        guard let activity, time.text != activity.taskTimeLine else { return }
        time.text = activity.taskTimeLine
        needsLayout = true
    }

    func update(_ activity: HostActivity) {
        self.activity = activity
        let detail = activity.detail
        let stage = detail?.value(atPointer: "/stage")?.taskText ?? ""
        let state = detail?.value(atPointer: "/status")?.taskText ?? ""
        let outcome = detail?.value(atPointer: "/result/outcome")?.taskText ?? ""
        let running = (state == "running" && stage != "queued") || state == "stopping"
        titleBar.title = localized("Task · \(activity.pluginName)")
        titleBar.setAccessibilityLabel(localized("Plugin") + " " + activity.pluginName)
        name.text = activity.taskTitle
        name.setAccessibilityLabel(activity.localizedName)
        updateTime()
        time.setAccessibilityLabel(localized("Status") + " " + activity.localizedStatus)
        time.setAccessibilityValue(activity.localizedStatus)

        let finalTitle = activity.taskAwaitsRestart ? localized("Awaiting restart") : localized("Finished")
        stages.update(title: finalTitle, stage: stage, step: activity.taskIsEnded ? 2 : running ? 1 : 0,
                      awaitingRestart: activity.taskAwaitsRestart, outcome: outcome)
        notice.isHidden = !activity.taskAwaitsRestart
        notice.update(message: localized("Finished, but a restart is required. This needs you; Spinnet will not restart for you."),
                      guidance: nil, repairTitle: nil, repair: {})
        progress.update(isBusy: running, label: activity.localizedStatus)
        progress.setAccessibilityRole(running ? .busyIndicator : nil)
        progress.setAccessibilityValue(running ? 1 : nil)
        progress.isHidden = !running
        progressLabel.isHidden = !running
        progressLabel.text = state == "stopping" ? localized("Stopping") : localized("Running")
        truncation.isHidden = detail?.value(atPointer: "/output_truncated") != .bool(true)
        if let text = detail?.value(atPointer: "/output")?.taskText, !text.isEmpty {
            outputText = text
        } else if case .array(let lines)? = detail?.value(atPointer: "/log") {
            outputText = lines.compactMap(\.taskText).joined(separator: "\n")
        } else {
            outputText = ""
        }
        stop.isHidden = activity.taskIsEnded
        stop.isEnabled = activity.canStop
        stop.accessibleName = localized("Stop \(activity.localizedName)")
        clear.isHidden = !activity.taskIsEnded
        clear.accessibleName = localized("Clear \(activity.localizedName)")
        needsLayout = true
    }

    override var fittingSize: NSSize {
        NSSize(width: bounds.width > 0 ? bounds.width : Self.boardSize.width,
               height: max(bounds.height, Self.boardSize.height))
    }

    override func layout() {
        super.layout()
        glass.frame = bounds
        let width = max(0, bounds.width - 2 * inset)
        titleBar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: HostStyle.titleBarHeight)
        pluginIcon.frame = NSRect(x: inset, y: 50, width: 30, height: 30)
        let textX = inset + 42
        let textWidth = max(0, width - 42)
        let nameHeight = max(21, name.size(forWidth: textWidth).height)
        name.frame = NSRect(x: textX, y: 50, width: textWidth, height: nameHeight)
        let timeHeight = max(16, time.size(forWidth: textWidth).height)
        time.frame = NSRect(x: textX, y: name.frame.maxY, width: textWidth, height: timeHeight)
        var y = time.frame.maxY + gap
        if !notice.isHidden {
            let height = notice.size(forWidth: width).height
            notice.frame = NSRect(x: inset, y: y, width: width, height: height)
            y += height + gap
        }
        if !progress.isHidden {
            let labelWidth = progressLabel.intrinsicContentSize.width
            progress.frame = NSRect(x: inset, y: y + 5, width: max(0, width - labelWidth - 8), height: 6)
            progressLabel.frame = NSRect(x: inset + width - labelWidth, y: y, width: labelWidth, height: 16)
            y += 16 + gap
        }
        stages.frame = NSRect(x: inset, y: y, width: width, height: 16)
        y = stages.frame.maxY + gap
        if !truncation.isHidden {
            truncation.frame = NSRect(x: inset, y: y, width: width, height: 16)
            y += 20
        }
        let buttonY = bounds.height - 16 - HostStyle.buttonHeight
        let height = min(max(0, buttonY - y - gap), (notice.isHidden ? 150 : 104) + max(0, bounds.height - Self.boardSize.height))
        well.frame = NSRect(x: inset, y: y, width: width, height: height)
        output.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let button = stop.isHidden ? clear : stop
        button.frame = NSRect(x: inset, y: buttonY, width: button.intrinsicContentSize.width, height: HostStyle.buttonHeight)
        close.frame = NSRect(x: bounds.width - inset - close.intrinsicContentSize.width, y: buttonY,
                             width: close.intrinsicContentSize.width, height: HostStyle.buttonHeight)
        output.tile()
        PluginCommandOutputView.updateOutput(outputText, in: output)
    }
}

private final class TaskDetailStages: HostView {
    private let titles = [localized("Queued"), localized("Running"), localized("Finished")].map {
        HostLabel($0, style: HostStyle.Settings.Font.bodySmStrong)
    }
    private let icons = (0..<3).map { _ in HostIconView(.circle, size: 14, color: .secondaryLabelColor) }

    override init() {
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.unknown)
        for title in titles {
            title.isSelectable = true
            title.accessibilityKind = .hidden
            addSubview(title)
        }
        for icon in icons { addSubview(icon) }
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(title: String, stage: String, step: Int, awaitingRestart: Bool, outcome: String) {
        titles[2].text = title
        setAccessibilityLabel(localized("Stage") + " " + stage)
        for (index, icon) in icons.enumerated() {
            if index == 2 && awaitingRestart {
                icon.icon = .warning.weight(.fill)
                icon.color = HostStyle.warningGlyph
            } else if index < step || (step == 2 && outcome == "succeeded") {
                icon.icon = .checkCircle
                icon.color = HostStyle.Status.done
            } else if index == step {
                icon.icon = step == 2 ? .warning.weight(.fill) : .circleDashed
                icon.color = step == 2 ? HostStyle.Status.failed : HostStyle.accent
            } else {
                icon.icon = .circle
                icon.color = .secondaryLabelColor
            }
            titles[index].style = index <= step ? HostStyle.Settings.Font.bodySmStrong : HostStyle.Settings.Font.bodySm
            titles[index].textColor = index <= step ? .labelColor : .secondaryLabelColor
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let natural = titles.map { $0.intrinsicContentSize.width }
        let available = max(0, bounds.width - 3 * 22)
        let total = natural.reduce(0, +)
        let widths = natural.map { $0 * min(1, available / max(1, total)) }
        let spacing = max(0, (available - total) / 2)
        var x: CGFloat = 0
        for (index, icon) in icons.enumerated() {
            icon.frame = NSRect(x: x, y: 1, width: 14, height: 14)
            titles[index].frame = NSRect(x: x + 22, y: 0, width: max(0, widths[index]), height: bounds.height)
            x += 22 + widths[index] + spacing
        }
    }
}

private extension JSONValue {
    var taskText: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }
}
