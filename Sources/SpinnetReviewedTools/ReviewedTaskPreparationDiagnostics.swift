import SpinnetCore
import Foundation
import OSLog

/// One bounded timing summary per preparation. Fixed stage names and elapsed
/// times are logged; package identities, source URLs and credentials are not.
struct ReviewedTaskPreparationDiagnostics {
    private static let logger = Logger(subsystem: "com.vulpsecula.Spinnet", category: "ReviewedTaskPreparation")
    private let started = ProcessInfo.processInfo.systemUptime
    private var stageStarted = ProcessInfo.processInfo.systemUptime
    private var completed: [String] = []
    private(set) var stage = "discovering Homebrew"
    private let progress: (String) -> Void

    init(progress: @escaping (String) -> Void = { _ in }) {
        self.progress = progress
        progress("Locating Homebrew…")
    }

    mutating func advance(_ next: String) {
        completed.append("\(stage)=\(Int((ProcessInfo.processInfo.systemUptime - stageStarted) * 1000))ms")
        stage = next; stageStarted = ProcessInfo.processInfo.systemUptime
        switch next {
        case "reading selected package metadata": progress("Reading selected package information…")
        case "checking package source trust": progress("Checking package sources…")
        default: break
        }
    }
    func finish(succeeded: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        let stages = (completed + ["\(stage)=\(Int((now - stageStarted) * 1000))ms"]).joined(separator: "; ")
        Self.logger.info("Preparation succeeded=\(succeeded, privacy: .public) total_ms=\(Int((now - started) * 1000), privacy: .public) stages=\(stages, privacy: .public)")
    }
}
