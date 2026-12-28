import AppKit
import SpinnetCore

extension HostActivity {
    var activityTitle: String {
        if let task, !task.isEnded, let count = task.packageCount, count > 1 { return localized("Upgrading \(count) packages") }
        return localized(titleText)
    }

    var activityRowTitle: String {
        let plugin = String(pluginName.prefix(128)), title = activityTitle
        return isKeepAwake && title == plugin ? plugin : localized("\(plugin): \(title)")
    }

    var activityRowStatus: String {
        switch kind {
        case .keepAwake(.stopOnly):
            return localized("Until stopped (Mac and display)")
        case .keepAwake(.after(let seconds, _)):
            if let duration = Self.duration(seconds) { return localized("\(duration) left") }
        case .task(let task) where task.awaitsRestart:
            return task.endedAt.map { localized("Awaiting restart (\(Self.relative($0)))") } ?? localized("Awaiting restart")
        case .task(let task) where task.state == .running:
            if let duration = Self.elapsed(since: task.startedAt) { return localized("Running (\(duration))") }
        case .keepAwake, .task, .unaccountedWork:
            break
        }
        return localizedStatus
    }

    var taskTimeLine: String {
        if let endedAt = task?.endedAt { return localized("Ended \(Self.relative(endedAt))") }
        if let time = Self.elapsed(since: task?.startedAt) { return localized("Started \(time) ago") }
        return localizedStatus
    }

    private static func elapsed(since start: Date?) -> String? {
        start.flatMap { duration(max(0, Int(Date().timeIntervalSince($0)))) }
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
    private let disclosure = HostIconView(.chevronRight, size: 14, color: .secondaryLabelColor)
    private let stop: HostCapsuleButton
    private let open: (() -> Void)?
    var displayedStatus: String { status.text }

    init(activity: HostActivity, pluginIcon: NSImage?, open: (() -> Void)?, onStop: @escaping () -> Void) {
        self.open = open
        stop = HostCapsuleButton(title: localized("Stop"), role: .destructiveText, height: HostStyle.Settings.Control.xs,
                                 action: onStop)
        super.init()
        frame.size = NSSize(width: 340, height: 52)
        icon.image = pluginIcon ?? LucideIcon.puzzle.image(size: 18)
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
        stop.setAccessibilityHelp(localized("Stop this activity."))
        stop.isHidden = !activity.canStop
        dot.isHidden = !(activity.task?.awaitsRestart == true)
        dot.layer?.cornerRadius = 3
        disclosure.isHidden = open == nil || activity.canStop
        for view in [icon, title, status, dot, disclosure, stop] as [NSView] { addSubview(view) }
        if open != nil {
            answerPointer(.row(inset: NSSize(width: HostStyle.Settings.Space.s1, height: 2)))
        }
        updateStatus(activity)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateStatus(_ activity: HostActivity) {
        status.text = activity.activityRowStatus
        status.setAccessibilityHelp(activity.localizedStatus)
        if activity.isKeepAwake {
            toolTip = localized("Mac and display stay awake while idle") + ". "
                + localized("Sleep, lid closure and low battery still apply")
            status.setAccessibilityHelp(toolTip)
        }
        needsLayout = true
    }

    override func mouseDown(with event: NSEvent) { pointerFeedback?.follow(event) }
    override func mouseDragged(with event: NSEvent) { pointerFeedback?.follow(event) }

    override func mouseUp(with event: NSEvent) {
        pointerFeedback?.follow(event)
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
