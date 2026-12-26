import Foundation

enum InsertionStep: String, Codable, CaseIterable {
    case inserted
    case setOKTextNotFound = "set_ok_text_not_found"
    case setOKUnverified = "set_ok_unverified"
    case noFocusedElement = "no_focused_element"
    case selectedTextNotSettable = "selected_text_not_settable"
    case setSelectedTextError = "set_selected_text_error"
    case accessibilityNotGranted = "accessibility_not_granted"
    case otherError = "other_error"
    case delivered
    case deliveredTextNotFound = "delivered_text_not_found"
    case deliveredUnverified = "delivered_unverified"
    case refusedPasswordField = "refused_password_field"
    case refusedNotFrontmost = "refused_not_frontmost"
    case refusedTargetGone = "refused_target_gone"
    case refusedSpinnetItself = "refused_spinnet_itself"
    case stoppedLostFront = "stopped_lost_front"

    var isHostSuccess: Bool {
        [.inserted, .setOKTextNotFound, .setOKUnverified, .delivered, .deliveredTextNotFound, .deliveredUnverified]
            .contains(self)
    }

    var summary: String {
        switch self {
        case .inserted: return "inserted"
        case .setOKTextNotFound: return "set OK, text not found"
        case .setOKUnverified: return "set OK, unverified"
        case .noFocusedElement: return "no focused element"
        case .selectedTextNotSettable: return "selected text not settable"
        case .setSelectedTextError: return "set error"
        case .accessibilityNotGranted: return "Accessibility not granted"
        case .otherError: return "other error"
        case .delivered: return "delivered"
        case .deliveredTextNotFound: return "delivered, text not found"
        case .deliveredUnverified: return "delivered, unverified"
        case .refusedPasswordField: return "refused: password field"
        case .refusedNotFrontmost: return "refused: not in front"
        case .refusedTargetGone: return "refused: App gone"
        case .refusedSpinnetItself: return "refused: Spinnet itself"
        case .stoppedLostFront: return "stopped: lost the front"
        }
    }
}

struct Attempt: Codable, Equatable {
    var step: InsertionStep
    var hostError: String?
    var readBack: ReadBack?
    var elapsedMilliseconds: Double
    var hostNotes: [String]? = nil
}

struct ReadBack: Codable, Equatable {
    var source: String
    var readable: Bool
    var axError: String?
    var valueLength: Int?
    var containsInsertedText: Bool
    var containsMarker: Bool
    var containsEmoji: Bool
    var excerpt: String?
}

struct ElementInfo: Codable, Equatable {
    var present: Bool
    var focusedElementError: String?
    var role: String?
    var subrole: String?
    var domIdentifier: String?
    var windowTitle: String?
    var selectedTextSettable: String?
    var selectedTextRangeSettable: String?
    var valueLength: Int?
}

struct SelectionResult: Codable, Equatable {
    var result: String
    var hostError: String?
    var detail: String?
}

struct IndependentCheck: Codable, Equatable {
    var label: String
    var source: String
    var observed: Bool
    var valueLength: Int?
    var containsInsertedText = false
    var containsMarker = false
    var containsEmoji = false
    var excerpt: String?
    var targetFocusedBefore: Bool?
    var targetFocusedAfter: Bool?
    var events: [String]?
    var detail: String?

    init(label: String, source: String, observed: Bool, detail: String?) {
        self.label = label
        self.source = source
        self.observed = observed
        self.detail = detail
    }

    init(label: String, source: String, value: String, text: InsertionText) {
        let readBack = HostInsertion.evaluate(value, for: text, source: source)
        self.label = label
        self.source = source
        observed = true
        valueLength = readBack.valueLength
        containsInsertedText = readBack.containsInsertedText
        containsMarker = readBack.containsMarker
        containsEmoji = readBack.containsEmoji
        excerpt = readBack.excerpt ?? (value.isEmpty ? nil : String(value.prefix(80)))
    }

    var summary: String {
        guard observed else { return "\(label): no observation" + (detail.map { " (\($0))" } ?? "") }
        if containsInsertedText { return "\(label): text present" }
        if containsMarker { return "\(label): marker without emoji" }
        return "\(label): text absent (\(valueLength ?? 0) chars)"
    }
}

struct KeystrokeExperiment: Codable, Equatable {
    var channels: [KeystrokeChannel]

    var summary: String {
        if let received = channels.first(where: { $0.received == true }) { return "received (\(received.channel))" }
        if channels.contains(where: { $0.received == nil && $0.skipped == nil }) { return "unverified" }
        return "not received"
    }
}

struct KeystrokeChannel: Codable, Equatable {
    /// "pid" (CGEventPostToPid to the App) or "HID" (the HID event tap,
    /// only while the App is frontmost).
    var channel: String
    var eventsPosted: Int
    var received: Bool?
    var check: IndependentCheck?
    var skipped: String?
}

struct PanelObservation: Codable, Equatable {
    var origin: String?
    var originIsTarget: Bool
    var targetFocusBeforePanel: ElementInfo?
    var panelState: ProbePanel.State?
    var frontmostWhilePanelKey: String?
    var targetStillFrontmost: Bool?
    var targetFocusWhilePanelKey: ElementInfo?
    var targetFocusedWindowWhilePanelKey: String?
    var hostCallOnMainWhilePanelKey: Attempt?
    var onMainCheck: IndependentCheck?
    var frontmostAfterClose: String?
    var targetFocusAfterClose: ElementInfo?
    var hostCallAfterClose: Attempt?
    var afterCloseCheck: IndependentCheck?
    var activation: String?
    var notes: [String] = []
}

struct ExperimentInfo: Codable, Equatable {
    var attribute: String
    var setResult: String
    var valueAfter: String?
}

struct ProbeRow: Codable, Equatable {
    var id: String
    var app: String
    var bundleID: String
    var appVersion: String?
    var toolkit: String
    var control: String
    var variant: String
    var expected: String
    var status: String
    var skipReason: String?
    var focusAction: String?
    var ownership: String?
    var frontmostAtInsertion: String?
    var focusedBefore: ElementInfo?
    var attempt: Attempt?
    var retry: Attempt?
    var focusedAfter: ElementInfo?
    var fixtureValue: String?
    var independentCheck: IndependentCheck?
    var keystrokes: KeystrokeExperiment?
    var selection: SelectionResult?
    var experiment: ExperimentInfo?
    var panel: PanelObservation?
    var cleanup: String?
    var notes: [String] = []
    var durationSeconds: Double?

    var finalStep: InsertionStep? { retry?.step ?? attempt?.step }
}

struct HostBuild: Codable, Equatable {
    var label = HostProvenance.label
    var commit: String
    var spinnetCoreTree: String
    var files: [String: String]
    var headIdentical: Bool
}

struct ProbeReport: Codable {
    var tool = "AXInsertionProbe"
    var mode: String
    var hostBuild: HostBuild
    var hostCall = HostProvenance.hostCall
    var startedAt: String
    var finishedAt: String?
    var machine: String
    var accessibilityTrusted: Bool
    var insertedTextPattern: String
    var rows: [ProbeRow]
    var notes: [String]
}

enum ReportWriter {
    static func write(_ report: ProbeReport, to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(report).write(to: directory.appendingPathComponent("results.json"), options: .atomic)
        try Data(markdown(report).utf8).write(to: directory.appendingPathComponent("results.md"), options: .atomic)
    }

    static func markdown(_ report: ProbeReport) -> String {
        var lines: [String] = []
        lines.append("# AX insertion matrix (\(report.mode))")
        lines.append("")
        lines.append("Host build: `\(report.hostBuild.commit)` (\(report.hostBuild.label)). Every insertion is a call of the Host's own")
        lines.append("`\(report.hostCall)`;")
        lines.append(report.hostBuild.files.sorted { $0.key < $1.key }.map { "`\($0.key)` blob `\($0.value)`" }.joined(separator: ", ")
                     + (report.hostBuild.headIdentical ? "" : " (differs from HEAD)") + ".")
        lines.append("")
        lines.append("| Item | Value |")
        lines.append("| --- | --- |")
        lines.append("| Started | \(report.startedAt) |")
        lines.append("| Finished | \(report.finishedAt ?? "not finished") |")
        lines.append("| Machine | \(report.machine) |")
        lines.append("| Probe trusted for Accessibility | \(report.accessibilityTrusted ? "yes" : "no") |")
        lines.append("| Inserted text | `\(report.insertedTextPattern)` |")
        lines.append("")
        lines.append("Result is the Host's outcome then the read-back of `kAXValue`; for a keystroke experiment it is")
        lines.append("whether the text arrived. \"Independent check\" is what holds the text without asking Accessibility:")
        lines.append("the page's own script (the DOM value, reported to the probe's local endpoint), the file the editor")
        lines.append("saved, or the fixture's own report. \"Retry\" is a second Host call 1 s after a failed first one.")
        lines.append("\"Host error shown\" is the exact text the Host shows.")
        lines.append("")
        lines.append("| App (version) | Toolkit | Control | Variant | Focused role / subrole | Result | Independent check | Host error shown | Retry | Selection | Expected | Notes |")
        lines.append("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
        for row in report.rows {
            let app = row.appVersion.map { "\(row.app) (\($0))" } ?? row.app
            let element = row.focusedBefore ?? row.focusedAfter
            var role: String
            if let element, element.present {
                role = [element.role, element.subrole].compactMap { $0 }.joined(separator: " / ")
            } else if element != nil {
                role = "none"
            } else {
                role = ""
            }
            if row.focusedBefore == nil, row.focusedAfter != nil { role += " (read after)" }
            let result: String
            let error: String
            switch row.status {
            case "ran" where row.keystrokes != nil:
                result = "keystrokes " + row.keystrokes!.summary
                error = ""
            case "ran":
                result = row.attempt.map(resultText) ?? ""
                error = row.attempt?.hostError.map { "`\($0)`" } ?? ""
            case "skipped":
                result = "skipped"
                error = ""
            default:
                result = row.status
                error = ""
            }
            let retry = row.retry.map(resultText) ?? ""
            let selection = row.selection?.result.replacingOccurrences(of: "_", with: " ") ?? ""
            var notes = row.notes
            if let reason = row.skipReason { notes.insert(reason, at: 0) }
            if let experiment = row.experiment {
                notes.append("\(experiment.attribute) set: \(experiment.setResult)")
            }
            if let fixture = row.fixtureValue { notes.append("fixture holds \(quoted(fixture))") }
            if let check = row.independentCheck {
                if let before = check.targetFocusedBefore { notes.append("page: field focused before \(before ? "yes" : "no")") }
                if let events = check.events, !events.isEmpty { notes.append("page events: \(events.suffix(6).joined(separator: ", "))") }
                if check.observed, !check.containsInsertedText, let excerpt = check.excerpt {
                    notes.append("\(check.label) holds \(quoted(excerpt))")
                }
            }
            if let panel = row.panel { notes.append(contentsOf: panelNotes(panel)) }
            notes.append(contentsOf: row.attempt?.hostNotes ?? [])
            for channel in row.keystrokes?.channels ?? [] {
                if let skipped = channel.skipped {
                    notes.append("\(channel.channel): not tried, \(skipped)")
                } else {
                    let seen = channel.received.map { $0 ? "received" : "not received" } ?? "unverified"
                    notes.append("\(channel.channel): \(channel.eventsPosted) events, \(seen)")
                }
            }
            if let action = row.focusAction { notes.append("focus: \(action)") }
            if let cleanup = row.cleanup, cleanup != "closed" { notes.append("cleanup: \(cleanup)") }
            let control = row.control.contains("<") ? "`\(row.control)`" : row.control
            let independent = row.independentCheck?.summary ?? ""
            lines.append("| " + [app, row.toolkit, control, row.variant, role, result, independent, error, retry, selection,
                                  row.expected, notes.joined(separator: "; ")].map(cell).joined(separator: " | ") + " |")
        }
        if !report.notes.isEmpty {
            lines.append("")
            lines.append("## Notes")
            lines.append("")
            lines.append(contentsOf: report.notes.map { "- \($0)" })
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    static func focusText(_ info: ElementInfo?) -> String {
        guard let info else { return "not read" }
        guard info.present else { return "none (\(info.focusedElementError ?? "?"))" }
        let role = [info.role, info.subrole].compactMap { $0 }.joined(separator: " / ")
        return role + (info.windowTitle.map { " in \(quoted($0))" } ?? "")
    }

    static func panelNotes(_ panel: PanelObservation) -> [String] {
        var notes: [String] = []
        notes.append("origin \(panel.origin ?? "none")\(panel.originIsTarget ? " (the target)" : " (NOT the target)")")
        if let state = panel.panelState {
            notes.append("panel key \(state.isKey ? "yes" : "no"), non-activating \(state.isNonActivating ? "yes" : "no"), its field first responder \(state.fieldIsFirstResponder ? "yes" : "no"), probe active \(state.probeIsActive ? "yes" : "no")")
        }
        if let front = panel.frontmostWhilePanelKey {
            notes.append("frontmost while panel key: \(front)\(panel.targetStillFrontmost == true ? " (the target)" : "")")
        }
        if panel.targetFocusBeforePanel != nil { notes.append("target focus before panel: \(focusText(panel.targetFocusBeforePanel))") }
        if panel.targetFocusWhilePanelKey != nil || panel.targetFocusedWindowWhilePanelKey != nil {
            notes.append("target focus while panel key: \(focusText(panel.targetFocusWhilePanelKey)); focused window \(panel.targetFocusedWindowWhilePanelKey ?? "not read")")
        }
        if let attempt = panel.hostCallOnMainWhilePanelKey {
            notes.append("same Host call on the main thread while panel key: \(resultText(attempt))\(attempt.hostError.map { " (`\($0)`)" } ?? "")")
        }
        if let check = panel.onMainCheck { notes.append("main-thread call, \(check.summary)") }
        if let activation = panel.activation { notes.append("activation: \(activation)") }
        if let front = panel.frontmostAfterClose { notes.append("frontmost after panel closed: \(front)") }
        if panel.targetFocusAfterClose != nil { notes.append("target focus after panel closed: \(focusText(panel.targetFocusAfterClose))") }
        if let attempt = panel.hostCallAfterClose {
            notes.append("same Host call after panel closed: \(resultText(attempt))\(attempt.hostError.map { " (`\($0)`)" } ?? "")")
        }
        if let check = panel.afterCloseCheck { notes.append("after close, \(check.summary)") }
        notes.append(contentsOf: panel.notes)
        return notes
    }

    static func resultText(_ attempt: Attempt) -> String {
        var text = attempt.step.summary
        if attempt.step.isHostSuccess, let readBack = attempt.readBack, attempt.step != .inserted, attempt.step != .delivered {
            if readBack.containsMarker && !readBack.containsEmoji { text += " (marker without emoji)" }
        }
        return text
    }

    static func quoted(_ text: String) -> String {
        let shown = text.count > 40 ? String(text.prefix(40)) + "…" : text
        return "\"\(shown)\""
    }

    static func cell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
    }
}
