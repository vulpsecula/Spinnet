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
        window.contentView = NSHostingView(rootView: TaskDetailContent(model: model))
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

private final class TaskDetailModel: ObservableObject {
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

private struct TaskDetailContent: View {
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
