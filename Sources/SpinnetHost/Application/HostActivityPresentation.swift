import AppKit
import SpinnetCore

extension HostActivity {
    var taskIsEnded: Bool { kind == "task" && detail?.value(atPointer: "/status") == .string("ended") }
    var taskAwaitsRestart: Bool {
        taskIsEnded && detail?.value(atPointer: "/result/outcome") == .string("awaiting restart") // Not localized: Task outcome
    }

    var taskTitle: String {
        if let count = taskPackageCount, count > 1, !taskIsEnded {
            return localized("Upgrading \(count) packages")
        }
        let owner = String(pluginName.prefix(128)) + " — "
        return localizedName.hasPrefix(owner) ? String(localizedName.dropFirst(owner.count)) : localizedName
    }

    var activityRowTitle: String {
        if kind == "task" { return localized("\(String(pluginName.prefix(128))): \(taskTitle)") }
        let owner = String(pluginName.prefix(128))
        if localizedName == "\(owner) — \(owner)" { return owner }
        return localizedName.replacingOccurrences(of: " — ", with: localized(": "))
    }

    var activityRowStatus: String {
        if kind == "keep_awake" {
            if let remainingSeconds, let duration = Self.duration(remainingSeconds) {
                return localized("\(duration) left")
            }
            if expiresAt == nil, status == "Until stopped" { // Not localized: Effect status
                return localized("Until stopped (Mac and display)")
            }
        }
        if taskAwaitsRestart {
            let time = taskEndedAt.map(Self.relative)
            return time.map { localized("Awaiting restart (\($0))") } ?? localized("Awaiting restart")
        }
        if kind == "task", detail?.value(atPointer: "/status") == .string("running"),
           let startedAt = taskStartedAt, let duration = Self.duration(max(0, Int(Date().timeIntervalSince(startedAt)))) {
            return localized("Running (\(duration))")
        }
        return localizedStatus
    }

    var taskTimeLine: String {
        if let endedAt = taskEndedAt { return localized("Ended \(Self.relative(endedAt))") }
        if let startedAt = taskStartedAt, let time = Self.duration(max(0, Int(Date().timeIntervalSince(startedAt)))) {
            return localized("Started \(time) ago")
        }
        return localizedStatus
    }

    private static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = HostLocalization.locale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private static func duration(_ seconds: Int) -> String? {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = HostLocalization.locale
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.maximumUnitCount = 2
        return formatter.string(from: TimeInterval(seconds))
    }
}

final class HostActivityMenuRow: HostView {
    private let icon = NSImageView()
    private let title = HostLabel(style: HostStyle.Settings.Font.bodyStrong)
    private let status = HostLabel(style: HostStyle.Settings.Font.bodySm, color: .secondaryLabelColor)
    private let dot = HostView()
    private let disclosure = HostIconView(.caretRight, size: 14, color: .secondaryLabelColor)
    private let stop: HostCapsuleButton
    private let open: (() -> Void)?
    var displayedStatus: String { status.text }

    init(activity: HostActivity, pluginIcon: NSImage?, open: (() -> Void)?, onStop: @escaping () -> Void) {
        self.open = open
        stop = HostCapsuleButton(title: localized("Stop"), role: .destructiveText, height: HostStyle.Settings.Control.xs,
                                 action: onStop)
        super.init()
        frame.size = NSSize(width: 340, height: 52)
        icon.image = pluginIcon ?? PhosphorIcon.puzzlePiece.image(size: 18)
        icon.contentTintColor = icon.image?.isTemplate == true ? HostStyle.accent : nil
        icon.setAccessibilityElement(false)
        icon.wantsLayer = true
        icon.layer?.cornerRadius = HostStyle.Settings.Radius.xs
        title.text = activity.activityRowTitle
        title.setAccessibilityLabel(activity.localizedName)
        title.lineLimit = 2
        status.lineLimit = 1
        stop.textStyle = HostStyle.Settings.Font.bodySmStrong
        stop.accessibleName = localized("Stop \(activity.localizedName)")
        stop.setAccessibilityHelp(localized("Stop this Host-owned activity."))
        stop.isHidden = !activity.canStop
        dot.isHidden = !activity.taskAwaitsRestart
        dot.layer?.cornerRadius = 3
        disclosure.isHidden = open == nil || activity.canStop
        for view in [icon, title, status, dot, disclosure, stop] as [NSView] { addSubview(view) }
        updateStatus(activity)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateStatus(_ activity: HostActivity) {
        status.text = activity.activityRowStatus
        status.setAccessibilityHelp(activity.localizedStatus)
        if activity.kind == "keep_awake" {
            toolTip = localized("Mac and display stay awake while idle") + ". "
                + localized("Sleep, lid closure and low battery still apply")
            status.setAccessibilityHelp(toolTip)
        }
        needsLayout = true
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { open?() }
    }

    override func updateLayerColors() {
        icon.layer?.backgroundColor = HostStyle.Settings.fill.cgColor
        dot.layer?.backgroundColor = HostStyle.Status.needsAttention.cgColor
    }

    static let inset = HostStyle.Settings.Space.s2_5
    static let textX = inset + 28 + HostStyle.Settings.Space.s2_5

    override func layout() {
        super.layout()
        // The Status Item board: padding 0 10, the 28 icon 10 from the text,
        // a status dot 4 from its own line (DESIGN.md, the grid).
        let inset = Self.inset
        icon.frame = NSRect(x: inset, y: 12, width: 28, height: 28)
        let size = stop.intrinsicContentSize
        stop.frame = NSRect(x: bounds.width - inset - size.width, y: (bounds.height - size.height) / 2,
                            width: size.width, height: size.height)
        disclosure.frame = NSRect(x: bounds.width - inset - 14, y: 19, width: 14, height: 14)
        let end = stop.isHidden ? (disclosure.isHidden ? bounds.width - inset : disclosure.frame.minX - inset)
            : stop.frame.minX - inset
        let textX = Self.textX
        let width = max(0, end - textX)
        let titleSize = title.size(forWidth: width)
        let height = 16 + titleSize.height
        let top = (bounds.height - height) / 2
        title.frame = NSRect(x: textX, y: top, width: width, height: titleSize.height)
        dot.frame = NSRect(x: textX, y: title.frame.maxY + 5, width: 6, height: 6)
        let shift: CGFloat = dot.isHidden ? 0 : 6 + HostStyle.Settings.glyphGap
        status.frame = NSRect(x: textX + shift, y: title.frame.maxY, width: max(0, width - shift), height: 16)
    }
}
