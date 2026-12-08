import AppKit
import SpinnetWindowing
import SpinnetCore
import SwiftUI

/// Windows read the Host's own Activity snapshots and do not open a Plugin.
final class TaskDetailWindows {
    private let activities: HostActivities
    private var windows: [String: TaskDetailWindow] = [:]

    init(activities: HostActivities) { self.activities = activities }

    func show(_ id: String) {
        guard let activity = activities.list().first(where: { $0.id == id && $0.kind == "task" }) else { return }
        if let window = windows[id] { window.present(); return }
        let window = TaskDetailWindow(activity: activity, activities: activities)
        window.onClose = { [weak self] in self?.windows[id] = nil }
        windows[id] = window
        window.present()
    }
}

private final class TaskDetailWindow: NSWindowController, NSWindowDelegate {
    var onClose: () -> Void = {}
    private let model: TaskDetailModel

    init(activity: HostActivity, activities: HostActivities) {
        model = TaskDetailModel(activity: activity, activities: activities)
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 580),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = activity.localizedName
        window.setAccessibilityLabel(localized("Task details for \(activity.localizedName)"))
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.minSize = NSSize(width: 440, height: 360)
        window.delegate = self
        let content = TaskDetailViewController(model: model)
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
    deinit { if let observation { activities.removeChangeObserver(observation) } }
}

final class TaskDetailViewController: HostViewController {
    private let model: TaskDetailModel
    private let detailView = TaskDetailView()

    init(model: TaskDetailModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
        observe(model)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        view = detailView
        detailView.stop.target = self
        detailView.stop.action = #selector(stopTask)
        applyModelState()
    }

    override func applyModelState() { detailView.update(model.activity) }

    @objc private func stopTask() { model.stop() }
}

private final class TaskDetailView: HostView {
    private static let inset: CGFloat = 20
    private static let spacing: CGFloat = 14
    private static let minimumOutputHeight: CGFloat = 160

    private let plugin = TaskDetailNamedLabel(HostLabel.sectionLabel(""))
    private let name = HostLabel("", style: HostStyle.TextStyle.sheetTitle)
    private let status = TaskDetailNamedLabel(HostLabel())
    private let stages = TaskDetailStages()
    private let notice = TaskRestartNotice()
    private let progress = NSProgressIndicator()
    private let outputTitle = HostLabel.sectionLabel(localized("Task output"))
    private let truncation = HostLabel(localized("Earlier output was truncated."), color: .secondaryLabelColor)
    private let output = PluginCommandOutputView.makeOutputView()
    let stop = TaskDetailStopButton(title: localized("Stop"), target: nil, action: nil)
    private var outputText = ""

    override init() {
        super.init()
        for label in [name, status.label, truncation] {
            label.updateHostEnvironment { $0.textScale = 1 }
        }
        for label in [plugin.label, name, status.label] { label.isSelectable = true }
        progress.style = .bar
        progress.isIndeterminate = true
        stop.contentTintColor = .systemRed
        stop.setAccessibilityElement(true)
        stop.setAccessibilityRole(.button)
        stop.setAccessibilityHelp(localized("Stop this Host-owned activity."))
        for part in [plugin, name, status, stages, notice, outputTitle, truncation, output, stop] {
            addSubview(part)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ activity: HostActivity) {
        let detail = activity.detail
        let stage = detail?.value(atPointer: "/stage")?.taskText ?? ""
        let state = detail?.value(atPointer: "/status")?.taskText ?? ""
        let outcome = detail?.value(atPointer: "/result/outcome")?.taskText ?? ""
        let needsUser = outcome == "awaiting restart" // Not localized: SpinnetCore's outcome
        let ended = state == "ended"
        let ongoing = state == "running" || state == "stopping"
        let colour = ended ? (needsUser ? HostStyle.Status.needsAttention : HostStyle.Status.done)
            : HostStyle.Status.ongoing

        let taskName = activity.localizedName
        let taskStatus = activity.localizedStatus
        plugin.update(text: localized("Task · \(activity.pluginName)"),
                      spokenName: localized("Plugin") + " " + activity.pluginName)
        if name.text != taskName { name.text = taskName }
        status.update(text: taskStatus, spokenName: localized("Status") + " " + taskStatus)
        if status.label.textColor != colour { status.label.textColor = colour }
        let outcomeTitle = ended && !outcome.isEmpty && outcome != "succeeded"
            ? outcome.capitalized : localized("Finished")
        stages.update(title: outcomeTitle, stage: stage, step: ended ? 2 : ongoing ? 1 : 0, colour: colour)
        notice.isHidden = !needsUser
        if ongoing && progress.superview == nil {
            addSubview(progress, positioned: .below, relativeTo: outputTitle)
            progress.startAnimation(nil)
        } else if !ongoing && progress.superview != nil {
            progress.stopAnimation(nil)
            progress.removeFromSuperview()
        }
        progress.setAccessibilityLabel(taskStatus)

        truncation.isHidden = detail?.value(atPointer: "/output_truncated") != .bool(true)
        if let text = detail?.value(atPointer: "/output")?.taskText, !text.isEmpty {
            outputText = text
        } else if case .array(let lines)? = detail?.value(atPointer: "/log") {
            outputText = lines.compactMap(\.taskText).joined(separator: "\n")
        } else {
            outputText = ""
        }
        stop.isEnabled = activity.canStop
        stop.spokenName = localized("Stop \(taskName)")
        needsLayout = true
    }

    override var fittingSize: NSSize {
        let width = bounds.width > 0 ? bounds.width : 440
        let layout = headerLayout(width: width)
        return NSSize(width: width, height: pixelRounded(layout.end + Self.minimumOutputHeight
                      + Self.spacing + stopHeight + Self.inset, .up))
    }

    override func layout() {
        super.layout()
        let layout = headerLayout(width: bounds.width)
        for (view, frame) in layout.items { view.frame = frame }
        let outputTop = pixelRounded(layout.end)
        let buttonTop = max(outputTop + Self.minimumOutputHeight + Self.spacing,
                            pixelRounded(bounds.height - Self.inset - stopHeight))
        stop.frame = NSRect(x: Self.inset + 8, y: buttonTop,
                           width: max(0, layout.width - 8), height: stopHeight)
        output.frame = NSRect(x: Self.inset, y: outputTop, width: layout.width,
                             height: max(Self.minimumOutputHeight, buttonTop - Self.spacing - outputTop))
        output.tile()
        PluginCommandOutputView.updateOutput(outputText, in: output)
    }

    private var stopHeight: CGFloat { stop.intrinsicContentSize.height }

    private func headerLayout(width: CGFloat) -> (items: [(NSView, NSRect)], end: CGFloat, width: CGFloat) {
        let contentWidth = max(0, width - 2 * Self.inset)
        var items: [(NSView, NSRect)] = []
        var y = Self.inset
        func place(_ view: NSView, size: NSSize, spacing: CGFloat) {
            let top = pixelRounded(y)
            let bottom = pixelRounded(y + size.height)
            items.append((view, NSRect(x: Self.inset, y: top, width: size.width, height: bottom - top)))
            y += size.height + spacing
        }
        place(plugin, size: plugin.label.size(forWidth: contentWidth), spacing: 10)
        place(name, size: name.size(forWidth: contentWidth), spacing: 10)
        place(status, size: status.label.size(forWidth: contentWidth), spacing: 10)
        place(stages, size: stages.intrinsicContentSize, spacing: notice.isHidden ? Self.spacing : 10)
        if !notice.isHidden {
            place(notice, size: notice.size(forWidth: contentWidth), spacing: Self.spacing)
        }
        if progress.superview != nil {
            place(progress, size: NSSize(width: contentWidth, height: progress.intrinsicContentSize.height),
                  spacing: Self.spacing)
        }
        place(outputTitle, size: outputTitle.size(forWidth: contentWidth), spacing: 4)
        if !truncation.isHidden {
            place(truncation, size: truncation.size(forWidth: contentWidth), spacing: 4)
        }
        return (items, y, contentWidth)
    }
}

/// The selectable text keeps its displayed value. The enclosing element
/// gives VoiceOver the context the visible label does not need to repeat.
private final class TaskDetailNamedLabel: HostView {
    let label: HostLabel

    init(_ label: HostLabel) {
        self.label = label
        super.init()
        label.accessibilityKind = .hidden
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(text: String, spokenName: String) {
        if label.text != text { label.text = text }
        setAccessibilityLabel(spokenName)
        setAccessibilityValue(label.isUppercased ? text.localizedUppercase : text)
    }

    override func layout() {
        super.layout()
        label.frame = bounds
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.staticText.rawValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}

private final class TaskDetailStopButton: NSButton {
    var spokenName = ""

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.button.rawValue
        case .description: return spokenName
        case .title: return nil
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityLabel() -> String? { spokenName }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
}

private final class TaskDetailStages: HostView {
    private let titles = [localized("Queued"), localized("Running"), localized("Finished")].map {
        HostLabel($0, style: HostStyle.TextStyle.secondary)
    }
    private let icons = (0..<3).map { _ in NSImageView() }
    private let bars = (0..<2).map { _ in CALayer() }
    private var colours: [NSColor] = []

    override init() {
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.unknown)
        for title in titles {
            title.updateHostEnvironment { $0.textScale = 1 }
            title.isSelectable = true
            title.accessibilityKind = .hidden
            addSubview(title)
        }
        for icon in icons {
            icon.setAccessibilityElement(false)
            icon.cell?.setAccessibilityElement(false)
            addSubview(icon)
        }
        for bar in bars { layer?.addSublayer(bar) }
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(title: String, stage: String, step: Int, colour: NSColor) {
        titles[2].text = title
        setAccessibilityLabel(localized("Stage") + " " + stage)
        for (index, icon) in icons.enumerated() {
            let symbol = index < step || step == 2 ? "checkmark.circle.fill" : index == step ? "circle.dotted" : "circle"
            icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: NSFont.systemFontSize, weight: .regular))
            icon.contentTintColor = index <= step ? colour : HostStyle.faded(.secondaryLabelColor, 0.6)
            titles[index].textColor = index <= step ? .labelColor : .secondaryLabelColor
        }
        colours = bars.indices.map { $0 < step ? colour : HostStyle.quietFill(0.15) }
        refreshLayerColors()
        needsLayout = true
    }

    override var intrinsicContentSize: NSSize {
        let sizes = titles.map { $0.size(forWidth: .infinity) }
        return NSSize(width: zip(icons, sizes).reduce(0) { $0 + symbolWidth($1.0) + 5 + $1.1.width } + 2 * 30,
                      height: sizes.map(\.height).max() ?? 0)
    }

    override func layout() {
        super.layout()
        var x: CGFloat = 0
        for (index, icon) in icons.enumerated() {
            if index > 0 {
                withoutLayerActions {
                    bars[index - 1].frame = NSRect(x: pixelRounded(x + 6), y: pixelRounded((bounds.height - 2) / 2),
                                                  width: 18, height: 2)
                }
                x += 30
            }
            let width = symbolWidth(icon)
            icon.frame = NSRect(x: pixelRounded(x), y: 0, width: width, height: bounds.height)
            x += width + 5
            let size = titles[index].size(forWidth: .infinity)
            titles[index].frame = NSRect(x: pixelRounded(x), y: pixelRounded((bounds.height - size.height) / 2),
                                         width: size.width, height: size.height)
            x += size.width
        }
    }

    override func updateLayerColors() {
        withoutLayerActions {
            for (bar, colour) in zip(bars, colours) { bar.backgroundColor = colour.cgColor }
        }
    }

    private func symbolWidth(_ icon: NSImageView) -> CGFloat { icon.image?.size.width ?? 0 }
}

private final class TaskRestartNotice: HostView {
    private let icon = NSImageView()
    private let label = HostLabel(localized("This needs you; Spinnet will not restart for you."),
                                  style: HostStyle.TextStyle.secondary, color: .systemOrange)
    private let inset: CGFloat = 10
    private let spacing: CGFloat = 8
    // SwiftUI's Label aligns the symbol and text on their first baselines.
    private let baselineOffset: CGFloat = 0.2

    override init() {
        super.init()
        label.updateHostEnvironment { $0.textScale = 1 }
        label.isSelectable = true
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular))
        icon.contentTintColor = .systemOrange
        icon.setAccessibilityElement(false)
        icon.cell?.setAccessibilityElement(false)
        layer?.cornerRadius = HostStyle.Radius.chip
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var iconSize: NSSize { icon.image?.size ?? .zero }
    private var labelX: CGFloat { inset + iconSize.width + spacing }

    func size(forWidth width: CGFloat) -> NSSize {
        let size = label.size(forWidth: max(1, width - labelX - inset))
        return NSSize(width: width, height: 2 * inset + max(iconSize.height, size.height + baselineOffset))
    }

    override func layout() {
        super.layout()
        icon.frame = NSRect(x: inset, y: pixelRounded((bounds.height - iconSize.height) / 2),
                            width: iconSize.width, height: iconSize.height)
        let size = label.size(forWidth: max(1, bounds.width - labelX - inset))
        label.frame = NSRect(x: pixelRounded(labelX), y: pixelRounded(inset + baselineOffset),
                             width: size.width, height: size.height)
    }

    override func updateLayerColors() {
        withoutLayerActions { layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.12).cgColor }
    }
}

struct TaskDetailContent: View {
    @ObservedObject var model: TaskDetailModel

    var body: some View {
        let activity = model.activity
        let detail = activity.detail
        let stage = detail?.value(atPointer: "/stage")?.taskText ?? ""
        let state = detail?.value(atPointer: "/status")?.taskText ?? ""
        let outcome = detail?.value(atPointer: "/result/outcome")?.taskText ?? ""
        let output: String = {
            if let text = detail?.value(atPointer: "/output")?.taskText, !text.isEmpty { return text }
            guard case .array(let lines)? = detail?.value(atPointer: "/log") else { return "" }
            return lines.compactMap(\.taskText).joined(separator: "\n")
        }()
        VStack(alignment: .leading, spacing: 14) {
            TaskDetailSummary(name: activity.localizedName, plugin: activity.pluginName,
                              status: activity.localizedStatus, stage: stage, state: state, outcome: outcome)
            if state == "running" || state == "stopping" {
                // A download percentage is not an installation percentage,
                // so the bar stays indeterminate.
                ProgressView().progressViewStyle(.linear)
                    .accessibilityLabel(activity.localizedStatus)
            }
            TaskDetailOutput(text: output, truncated: detail?.value(atPointer: "/output_truncated") == .bool(true))
            HStack {
                Spacer()
                TaskStopButton(name: activity.localizedName, enabled: activity.canStop) { model.stop() }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private extension JSONValue {
    var taskText: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }
}

/// The Task's name, owner and state, and the stages it passes through
/// (#142): Queued, Running, then Finished or its outcome.
private struct TaskDetailSummary: View {
    let name: String
    let plugin: String
    let status: String
    let stage: String
    let state: String
    let outcome: String

    private var step: Int {
        switch state {
        case "running", "stopping": return 1
        case "ended": return 2
        default: return 0
        }
    }

    private var needsUser: Bool { outcome == "awaiting restart" } // Not localized: SpinnetCore's outcome
    private var statusColour: Color {
        state == "ended" ? (needsUser ? SwiftUIHostStyle.Status.needsAttention : SwiftUIHostStyle.Status.done) : SwiftUIHostStyle.Status.ongoing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(localized("Task · \(plugin)")).hostSectionLabel()
                .accessibilityLabel(localized("Plugin") + " " + plugin)
            Text(name).font(SwiftUIHostStyle.Font.sheetTitle)
            Text(status).font(SwiftUIHostStyle.Font.body).foregroundStyle(statusColour)
                .accessibilityLabel(localized("Status") + " " + status)
            HStack(spacing: 6) {
                let finalStep = state == "ended" && !outcome.isEmpty && outcome != "succeeded" // Not localized: SpinnetCore's outcome
                    ? outcome.capitalized : localized("Finished")
                ForEach(Array([localized("Queued"), localized("Running"), finalStep].enumerated()), id: \.offset) { index, title in
                    if index > 0 {
                        Rectangle().fill(index <= step ? statusColour : Color.primary.opacity(0.15))
                            .frame(width: 18, height: 2)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: index < step || (index == step && state == "ended") ? "checkmark.circle.fill"
                              : index == step ? "circle.dotted" : "circle")
                            .foregroundStyle(index <= step ? statusColour : Color.secondary.opacity(0.6))
                        Text(title).font(SwiftUIHostStyle.Font.secondary)
                            .foregroundStyle(index <= step ? Color.primary : Color.secondary)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(localized("Stage") + " " + stage)
            if needsUser {
                Label(localized("This needs you; Spinnet will not restart for you."), systemImage: "exclamationmark.triangle.fill")
                    .font(SwiftUIHostStyle.Font.secondary)
                    .foregroundStyle(.orange)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: HostStyle.Radius.chip))
            }
        }
        .textSelection(.enabled)
    }
}

private struct TaskDetailOutput: View {
    let text: String
    let truncated: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localized("Task output")).hostSectionLabel()
            if truncated { Text(localized("Earlier output was truncated.")).foregroundStyle(.secondary) }
            PluginCommandOutputView(text: text).frame(minHeight: 160, maxHeight: .infinity)
        }
    }
}

/// The native Stop control is reachable through the macOS accessibility
/// action as well as a mouse or keyboard click.
private struct TaskStopButton: NSViewRepresentable {
    let name: String
    let enabled: Bool
    let stop: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(stop: stop) }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: localized("Stop"), target: context.coordinator, action: #selector(Coordinator.press(_:)))
        // Stop reads in red; it never promises rollback.
        button.contentTintColor = .systemRed
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.stop = stop
        button.isEnabled = enabled
        button.setAccessibilityLabel(localized("Stop \(name)"))
        button.setAccessibilityHelp(localized("Stop this Host-owned activity."))
    }

    final class Coordinator: NSObject {
        var stop: () -> Void
        init(stop: @escaping () -> Void) { self.stop = stop }
        @objc func press(_ sender: Any?) { stop() }
    }
}
