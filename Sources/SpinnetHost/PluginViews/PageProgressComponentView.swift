import Accessibility
import AppKit
import SpinnetCore

final class PageProgressComponentView: PageLayoutView, AXCustomContentProvider {
    private let title = HostLabel(style: HostTextStyle(size: 13, weight: .semibold))
    /// The Progress board's Cancel is a 28-high button, as a page action.
    let cancel = PagePresentationButton(size: .large)
    private let percentage = HostLabel(style: HostTextStyle(size: 12, monospacedDigit: true), color: PluginUIStyle.List.secondary)
    /// A finished task's mark before its title: a filled check, warning or
    /// cross in the state's colour, as on the Progress board.
    let stateSymbol = NSImageView()
    private let status = HostLabel(style: HostTextStyle(size: 12), color: PluginUIStyle.List.secondary)
    let indicator = NSProgressIndicator()
    let colouredBar = PageColouredBarComponentView()
    let stepper = StageStepper()
    private var animating = false
    private var state: PluginPageProgress.State = .running
    var accessibilityCustomContent: [AXCustomContent]!
    private let nativeBarHeight: CGFloat = 20
    private static let symbolSide: CGFloat = 16

    override init() {
        super.init()
        indicator.style = .bar
        indicator.minValue = 0
        indicator.maxValue = 1
        indicator.setAccessibilityElement(false)
        stateSymbol.imageScaling = .scaleNone
        stateSymbol.setAccessibilityRole(.image)
        status.lineLimit = 2
        status.accessibilityKind = .hidden
        percentage.accessibilityKind = .hidden
        for child in [title, cancel, percentage, stateSymbol, indicator, colouredBar, stepper, status] as [NSView] {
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
        let finished = Self.finish(progress.state)
        stateSymbol.isHidden = finished == nil
        if let finished {
            stateSymbol.image = NSImage(systemSymbolName: finished.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
            stateSymbol.contentTintColor = finished.color
            stateSymbol.setAccessibilityLabel(finished.label)
        }
        stateSymbol.setAccessibilityElement(!stateSymbol.isHidden)
        status.text = progress.status ?? ""
        status.isHidden = status.text.isEmpty

        let running = progress.state == .running || progress.state == .cancelling
        let color = progress.style?.color?.nsColor
        // Stages without a value need no bar: the stepper shows how far the
        // task got. Otherwise a finished task keeps its bar, in its state's
        // colour, at the value it reached: whole when it succeeded.
        let showsBar = progress.value != nil || progress.stages.isEmpty
        let finishedValue = progress.state == .succeeded ? 1 : progress.value
        colouredBar.isHidden = running ? !(progress.value != nil && color != nil) : (finished == nil || finishedValue == nil || !showsBar)
        if running, let value = progress.value, let color {
            colouredBar.value = value
            colouredBar.color = color
        } else if let finished, let finishedValue {
            colouredBar.value = finishedValue
            colouredBar.color = finished.color
        }
        indicator.isHidden = !running || !colouredBar.isHidden || !showsBar
        let indefinite = progress.value == nil
        if indicator.isIndeterminate != indefinite { indicator.isIndeterminate = indefinite }
        if let value = progress.value { indicator.doubleValue = value }
        let shouldAnimate = !indicator.isHidden && indefinite
        if shouldAnimate != animating {
            animating = shouldAnimate
            if shouldAnimate { indicator.startAnimation(nil) } else { indicator.stopAnimation(nil) }
        }
        // The percentage only when the Plugin gave a value; never derived.
        percentage.isHidden = !(running && progress.value != nil) || !cancel.isHidden
        percentage.text = progress.value.map { "\(Int(($0 * 100).rounded()))%" } ?? "" // Not localized: a percentage

        stepper.update(progress.stages.map { ($0.title, progress.state(of: $0)) })
        stepper.isHidden = progress.stages.isEmpty
        setAccessibilityLabel(progress.title ?? localized("Progress"))
        let summary = AXCustomContent(label: localized("Progress"), value: progress.accessibilityValue)
        summary.importance = .high
        accessibilityCustomContent = [summary]
        var accessibleViews: [NSView] = [title, stateSymbol, cancel]
        indicator.setAccessibilityElement(!indicator.isHidden && !indefinite)
        if !indefinite { accessibleViews.append(indicator) }
        setAccessibilityChildren(accessibleViews.filter { !$0.isHidden })
        invalidatePageLayout()
    }

    private static func finish(_ state: PluginPageProgress.State) -> (symbol: String, color: NSColor, label: String)? {
        switch state {
        case .succeeded: return ("checkmark.circle.fill", PluginUIStyle.Progress.done, localized("Done"))
        case .failed: return ("exclamationmark.circle.fill", PluginUIStyle.Progress.failed, localized("Failed"))
        case .cancelled: return ("xmark.circle.fill", PluginUIStyle.Progress.cancelled, localized("Cancelled"))
        case .running, .cancelling: return nil
        }
    }

    override func accessibilityChildren() -> [Any]? {
        let children = super.accessibilityChildren()
        // The native determinate control is exposed in a standalone group.
        // In a scrolling page the containing group supplies the summary.
        guard enclosingScrollView != nil else { return children }
        return children?.filter { ($0 as AnyObject) !== indicator }
    }

    /// A glyph or dot sits 4 from its own label; the block's title, bar and
    /// status sit 8 apart.
    static let glyphGap = HostStyle.Settings.Space.s1
    static let blockGap = HostStyle.Settings.Space.s2

    private func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let button = cancel.isHidden ? .zero : cancel.intrinsicContentSize
        let trailing = !cancel.isHidden ? button : percentage.isHidden ? .zero : percentage.intrinsicContentSize
        // DESIGN.md, the grid: a Task state glyph sits 4 from its title.
        let lead: CGFloat = stateSymbol.isHidden ? 0 : Self.symbolSide + Self.glyphGap
        let available = width - lead - trailing.width - (trailing == .zero ? 0 : 8)
        let heading = title.isHidden ? .zero : title.size(forWidth: max(1, available))
        let rowHeight = max(heading.height, trailing.height, stateSymbol.isHidden ? 0 : Self.symbolSide)
        if placing {
            place(stateSymbol, y: (rowHeight - Self.symbolSide) / 2, size: .init(width: Self.symbolSide, height: Self.symbolSide))
            place(title, x: lead, y: (rowHeight - heading.height) / 2, size: heading)
            place(cancel, x: width - button.width, y: (rowHeight - button.height) / 2, size: button)
            let pct = percentage.intrinsicContentSize
            place(percentage, x: width - pct.width, y: (rowHeight - pct.height) / 2, size: pct)
        }
        var y = rowHeight
        if !indicator.isHidden || !colouredBar.isHidden {
            y += rowHeight > 0 ? Self.blockGap : 0
            let barHeight = indicator.isHidden ? colouredBar.intrinsicContentSize.height : nativeBarHeight
            if placing {
                place(indicator.isHidden ? colouredBar : indicator, y: y, size: .init(width: width, height: barHeight))
            }
            y += barHeight
        }
        if !stepper.isHidden {
            y += Self.blockGap
            let height = stepper.size(forWidth: width).height
            if placing { place(stepper, y: y, size: .init(width: width, height: height)) }
            y += height
        }
        if !status.isHidden {
            y += Self.blockGap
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

    /// The stages across the width, after the Progress board: an 18-point
    /// dot for each over its 11-point name, joined by a 2-point line that
    /// is green up to the stage under way. Done stages are a green check,
    /// a failed one a red cross, the current one the system's spinner in an
    /// accent ring, and those to come a quiet dot.
    final class StageStepper: PageLayoutView {
        private(set) var dots: [StageDot] = []
        private var lines: [CALayer] = []
        private var labels: [HostLabel] = []
        private(set) var states: [PluginPageProgress.StageState] = []
        static let dotSide: CGFloat = 18

        override init() {
            super.init()
            setAccessibilityElement(false)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func update(_ stages: [(title: String, state: PluginPageProgress.StageState)]) {
            while dots.count < stages.count {
                let dot = StageDot()
                let label = HostLabel(style: HostTextStyle(size: 11))
                label.accessibilityKind = .hidden
                label.alignment = .center
                label.lineLimit = 1
                let line = CALayer()
                layer?.insertSublayer(line, at: 0)
                addSubview(dot)
                addSubview(label)
                dots.append(dot); labels.append(label); lines.append(line)
            }
            while dots.count > stages.count {
                dots.removeLast().removeFromSuperview()
                labels.removeLast().removeFromSuperview()
                lines.removeLast().removeFromSuperlayer()
            }
            states = stages.map(\.state)
            for (index, stage) in stages.enumerated() {
                dots[index].show(stage.state)
                labels[index].text = stage.title
                labels[index].style = HostTextStyle(size: 11, weight: stage.state == .current || stage.state == .failed ? .semibold : .medium)
                labels[index].textColor = switch stage.state {
                case .current: PluginUIStyle.List.title
                case .failed: PluginUIStyle.Progress.failedText
                case .done: PluginUIStyle.fieldLabel
                case .pending: PluginUIStyle.Progress.pendingText
                }
            }
            refreshLayerColors()
            invalidatePageLayout()
        }

        override func updateLayerColors() {
            for (index, line) in lines.enumerated() {
                // The line from this stage to the next is green once the
                // next one has been reached.
                let reached = index + 1 < states.count && states[index + 1] != .pending
                line.backgroundColor = (reached ? PluginUIStyle.Progress.done : PluginUIStyle.Progress.track).cgColor
                line.isHidden = index + 1 >= states.count
            }
        }

        override func size(forWidth width: CGFloat) -> NSSize {
            .init(width: width, height: dots.isEmpty ? 0 : Self.dotSide + PageProgressComponentView.glyphGap + 14)
        }

        override func layout() {
            super.layout()
            guard !dots.isEmpty else { return }
            let column = bounds.width / CGFloat(dots.count)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for index in dots.indices {
                let centre = column * (CGFloat(index) + 0.5)
                place(dots[index], x: centre - Self.dotSide / 2, y: 0, size: .init(width: Self.dotSide, height: Self.dotSide))
                place(labels[index], x: column * CGFloat(index), y: Self.dotSide + PageProgressComponentView.glyphGap, size: .init(width: column, height: 14))
                lines[index].frame = CGRect(x: centre, y: Self.dotSide / 2 - 1, width: column, height: 2)
            }
            CATransaction.commit()
        }
    }

    final class StageDot: HostView {
        private let glyph = NSImageView()
        private let spinner = NSProgressIndicator()
        private(set) var state: PluginPageProgress.StageState = .pending

        override init() {
            super.init()
            layer?.cornerRadius = StageStepper.dotSide / 2
            spinner.style = .spinning
            spinner.controlSize = .mini
            spinner.isIndeterminate = true
            spinner.isDisplayedWhenStopped = false
            glyph.imageScaling = .scaleNone
            for view in [glyph, spinner] as [NSView] {
                view.setAccessibilityElement(false)
                addSubview(view)
            }
            setAccessibilityElement(false)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func show(_ state: PluginPageProgress.StageState) {
            guard self.state != state || glyph.image == nil && state != .pending && state != .current else { return }
            self.state = state
            spinner.isHidden = state != .current
            if state == .current { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
            let name: String? = switch state {
            case .done: "checkmark"
            case .failed: "xmark"
            case .current, .pending: nil
            }
            glyph.image = name.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }?
                .withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
            glyph.contentTintColor = .white
            glyph.isHidden = name == nil
            refreshLayerColors()
            needsLayout = true
        }

        override func updateLayerColors() {
            let style = PluginUIStyle.Progress.self
            layer?.borderWidth = state == .current ? 2 : 0
            layer?.borderColor = HostStyle.accent.cgColor
            layer?.backgroundColor = switch state {
            case .done: style.done.cgColor
            case .failed: style.failed.cgColor
            case .current: PluginUIStyle.List.card.cgColor
            case .pending: style.track.cgColor
            }
        }

        override func layout() {
            super.layout()
            glyph.frame = bounds
            spinner.frame = bounds.insetBy(dx: 3, dy: 3)
        }
    }
}
