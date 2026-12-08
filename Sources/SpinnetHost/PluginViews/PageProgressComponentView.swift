import Accessibility
import AppKit
import SpinnetCore

final class PageProgressComponentView: PageLayoutView, AXCustomContentProvider {
    private let title = HostLabel(style: HostTextStyle(size: 12, weight: .medium))
    private let cancel = PagePresentationButton(size: .small)
    private let stateLabel = HostLabel(style: HostTextStyle(size: 10), color: .secondaryLabelColor)
    private let stateIcon = StateMark()
    private let stateSymbol = NSImageView()
    private let status = HostLabel(style: HostTextStyle(size: 10), color: .secondaryLabelColor)
    let indicator = NSProgressIndicator()
    private let colouredBar = PageColouredBarComponentView()
    private let stages = HostView()
    private var stageRows: [String: StageRow] = [:]
    private var stageIDs: [String] = []
    private var animating = false
    private var state: PluginPageProgress.State = .running
    var accessibilityCustomContent: [AXCustomContent]!
    private let nativeBarHeight: CGFloat = 20

    override init() {
        super.init()
        indicator.style = .bar
        indicator.minValue = 0
        indicator.maxValue = 1
        indicator.setAccessibilityElement(false)
        stateIcon.setAccessibilityRole(.image)
        stateIcon.setAccessibilityChildren([])
        stateIcon.addSubview(stateSymbol)
        status.lineLimit = 2
        status.accessibilityKind = .hidden
        for child in [title, cancel, stateLabel, stateIcon, indicator, colouredBar, stages, status] as [NSView] {
            addSubview(child)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ progress: PluginPageProgress, model: PluginPageModel) {
        state = progress.state
        title.text = progress.title ?? ""
        title.isHidden = progress.title == nil
        cancel.isHidden = progress.cancel == nil || !(progress.offersCancel || progress.state == .cancelling)
        cancel.title = progress.state == .cancelling ? localized("Cancelling…") : progress.cancel?.title ?? ""
        cancel.isEnabled = progress.state != .cancelling
        cancel.setAccessibilityLabel([progress.cancel?.title, progress.title].compactMap { $0 }.joined(separator: " "))
        cancel.onPress = { [weak model] in
            guard let model, let action = progress.cancel?.id else { return }
            let pending = model.session.isPending {
                if case .pageActionChosen(let page, let selected, _, _) = $0 {
                    return page == model.page.id && selected == action
                }
                return false
            }
            if !pending { model.chooseCancel(of: progress) }
        }
        stateLabel.isHidden = progress.state != .cancelled
        stateLabel.text = localized("Cancelled")
        stateIcon.isHidden = progress.state != .succeeded && progress.state != .failed
        let succeeded = progress.state == .succeeded
        stateSymbol.image = Self.symbol(succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
        stateSymbol.contentTintColor = succeeded ? .systemGreen : .systemOrange
        stateIcon.setAccessibilityElement(!stateIcon.isHidden)
        stateIcon.setAccessibilityLabel(succeeded ? localized("Done") : localized("Failed"))
        status.text = progress.status ?? ""
        status.isHidden = status.text.isEmpty

        let running = progress.state == .running || progress.state == .cancelling
        let color = progress.style?.color?.nsColor
        colouredBar.isHidden = !(running && progress.value != nil && color != nil)
        if let value = progress.value, let color {
            colouredBar.value = value
            colouredBar.color = color
        }
        indicator.isHidden = !running || !colouredBar.isHidden
        let indefinite = progress.value == nil
        if indicator.isIndeterminate != indefinite { indicator.isIndeterminate = indefinite }
        if let value = progress.value { indicator.doubleValue = value }
        let shouldAnimate = !indicator.isHidden && indefinite
        if shouldAnimate != animating {
            animating = shouldAnimate
            if shouldAnimate { indicator.startAnimation(nil) } else { indicator.stopAnimation(nil) }
        }

        stageIDs = progress.stages.map(\.id)
        for id in stageRows.keys.filter({ !stageIDs.contains($0) }) {
            stageRows.removeValue(forKey: id)?.removeFromSuperview()
        }
        for stage in progress.stages {
            let row = stageRows[stage.id] ?? StageRow()
            if row.superview == nil {
                stageRows[stage.id] = row
                stages.addSubview(row)
            }
            row.update(stage.title, state: progress.state(of: stage))
        }
        stages.isHidden = stageIDs.isEmpty
        setAccessibilityLabel(progress.title ?? localized("Progress"))
        let summary = AXCustomContent(label: localized("Progress"), value: progress.accessibilityValue)
        summary.importance = .high
        accessibilityCustomContent = [summary]
        var accessibleViews: [NSView] = [title, stateLabel, stateIcon, cancel]
        indicator.setAccessibilityElement(!indicator.isHidden && !indefinite)
        if !indefinite { accessibleViews.append(indicator) }
        setAccessibilityChildren(accessibleViews.filter { !$0.isHidden })
        invalidatePageLayout()
    }

    override func accessibilityChildren() -> [Any]? {
        let children = super.accessibilityChildren()
        // The native determinate control is exposed in a standalone group.
        // In a scrolling page the containing group supplies the summary.
        guard enclosingScrollView != nil else { return children }
        return children?.filter { ($0 as AnyObject) !== indicator }
    }

    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
    }

    private func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let button = cancel.isHidden ? .zero : cancel.intrinsicContentSize
        let isFailure = state == .failed
        let mark = !stateIcon.isHidden ? NSSize(width: isFailure ? 16 : 15, height: isFailure ? 16 : 15)
            : stateLabel.isHidden ? .zero : stateLabel.intrinsicContentSize
        let available = width - button.width - (cancel.isHidden ? 0 : 8) - mark.width - (mark == .zero ? 0 : 8) - 4
        let heading = title.isHidden ? .zero : title.size(forWidth: max(1, available))
        var y = max(button.height, mark.height, heading.height)
        if placing {
            let alignment: FloatingPointRoundingRule = cancel.isHidden ? .toNearestOrAwayFromZero : .down
            place(title, y: pixelRounded((y - heading.height) / 2, alignment), size: heading)
            place(cancel, x: width - button.width, y: 0, size: button)
            let x = width - button.width - (cancel.isHidden ? 0 : 8) - mark.width
            place(stateIcon.isHidden ? stateLabel : stateIcon, x: x, y: (y - mark.height) / 2, size: mark)
            if !stateIcon.isHidden { stateSymbol.frame = stateIcon.bounds }
        }
        if !indicator.isHidden || !colouredBar.isHidden {
            y += 6
            let barHeight = indicator.isHidden ? colouredBar.intrinsicContentSize.height : nativeBarHeight
            if placing {
                place(indicator.isHidden ? colouredBar : indicator, y: y, size: .init(width: width, height: barHeight))
            }
            y += barHeight
        }
        if !stages.isHidden {
            y += 6
            let rows = stageIDs.compactMap { stageRows[$0] }
            var stageY: CGFloat = 0
            for row in rows {
                let size = row.size(forWidth: width)
                if placing { place(row, y: stageY, size: size) }
                stageY += size.height + 2
            }
            stageY -= 2
            if placing { place(stages, y: y, size: .init(width: width, height: stageY)) }
            y += stageY
        }
        if !status.isHidden {
            y += 6
            let size = status.size(forWidth: width)
            if placing { place(status, y: y, size: size) }
            y += size.height
        }
        return y
    }

    override func size(forWidth width: CGFloat) -> NSSize { .init(width: width, height: arrange(width: width, placing: false)) }

    override func layout() {
        super.layout()
        _ = arrange(width: bounds.width, placing: true)
    }

    private final class StateMark: PageLayoutView {
        override func accessibilityFrame() -> NSRect {
            window.map { $0.convertToScreen(convert(bounds.insetBy(dx: 1, dy: 1), to: nil)) } ?? .zero
        }
    }

    private final class StageRow: PageLayoutView {
        private let icon = NSImageView()
        private let spinner = NSProgressIndicator()
        private let label = HostLabel(style: HostTextStyle(size: 10))
        private var state: PluginPageProgress.StageState?

        override init() {
            super.init()
            spinner.style = .spinning
            spinner.controlSize = .mini
            spinner.isIndeterminate = true
            spinner.isDisplayedWhenStopped = false
            for view in [icon, spinner, label] as [NSView] { addSubview(view) }
            icon.setAccessibilityElement(false)
            spinner.setAccessibilityElement(false)
            label.accessibilityKind = .hidden
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func update(_ title: String, state: PluginPageProgress.StageState) {
            label.text = title
            label.textColor = state == .pending ? .secondaryLabelColor : .labelColor
            guard self.state != state else { return }
            self.state = state
            spinner.isHidden = state != .current
            icon.isHidden = !spinner.isHidden
            if state == .current { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
            switch state {
            case .done:
                icon.image = PageProgressComponentView.symbol("checkmark.circle.fill")
                icon.contentTintColor = .systemGreen
            case .failed:
                icon.image = PageProgressComponentView.symbol("xmark.circle.fill")
                icon.contentTintColor = .systemOrange
            case .pending:
                icon.image = PageProgressComponentView.symbol("circle")
                icon.contentTintColor = .tertiaryLabelColor
            case .current:
                break
            }
            invalidatePageLayout()
        }

        private var markSize: NSSize {
            state == .current ? .init(width: 10, height: 10) : .init(width: 15, height: 15)
        }

        override func size(forWidth width: CGFloat) -> NSSize {
            let text = label.size(forWidth: max(1, width - markSize.width - 6))
            return .init(width: width, height: max(markSize.height, text.height))
        }

        override func layout() {
            super.layout()
            let x = markSize.width + 6
            let text = label.size(forWidth: max(1, bounds.width - x))
            place(spinner.isHidden ? icon : spinner, y: (bounds.height - markSize.height) / 2, size: markSize)
            place(label, x: x, y: (bounds.height - text.height) / 2, size: text)
        }
    }
}
