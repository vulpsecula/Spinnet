import Foundation

struct MeasurementOptions {
    enum Mode: String {
        case sessions
        case appFootprint = "app-footprint"
        case authority
    }

    var mode = Mode.sessions
    var helperURL: URL?
    var fixtureURL: URL?
    var updateURL: URL?
    var outputURL: URL?
    var openSamples = 20
    var eventSamples = 50
    var typingSamples = 20
    var keystrokeIntervals: [Int] = [50, 160]
    var memoryCycles = 5
    var queries: [String]?
    var memoryQueries = 3
    /// The event the event and idle-retirement scenarios send: nil chooses
    /// the fixture's `again` action, as the Typing Probe offers; a query
    /// types it into the `query` field instead, for a Plugin whose only
    /// events are field changes, debounce included.
    var eventQuery: String?
    var pageField = "query"
    var rangeRounds = 0
    var idleRetirements = 2
    var memorySamples = 10
    var settleMilliseconds = 300
    var machineIdle = "unknown"
    var note = ""
    var gitRevision = "unknown"
    var hostProcessName = "SpinnetHost"
    var hostProcessID: Int32?
    var helperProcessName = "SpinnetPluginHelper"

    static let usage = """
        usage: SpinnetViewSessionMeasurement [app-footprint | authority] [options]

        Measures View Session latency and memory over the real SpinnetPluginHelper
        (W13 #60), keeps every raw sample and reports p50, p95 and max with the run
        conditions. Run it through script/measure_view_sessions.sh, which builds
        the release configuration first.

          --helper PATH               SpinnetPluginHelper to run (default: next to this tool)
          --fixture PATH              Plugin package with a Smart Jump-like form
                                      (default: Tests/Fixtures/TypingProbe.spinnetplugin)
          --output DIR                Where samples and summaries go
                                      (default: tmp/measurements/view-sessions/<time>)
          --quick                     A short trial: 5 samples each, 1 memory cycle,
                                      no idle retirement
          --open-samples N            Views opened, cold and warm each (default 20)
          --event-samples N           View Event round trips, cold and warm each (default 50)
          --typing-samples N          Typed queries per interval, cold and warm each (default 20)
          --keystroke-intervals MS,…  Time between keystrokes (default 50,160)
          --queries Q1|Q2|…           Queries typed in turn, separated by | (default:
                                      Smart Jump-like links, sums and searches)
          --event-query TEXT          Send a field change of `query` to TEXT for the event
                                      and idle-retirement scenarios instead of choosing
                                      the `again` action; its time includes the debounce
          --memory-queries N          Queries typed in each memory cycle (default 3)
          --field ID                  The field typed into (default query); for a page,
                                      its other inputs keep their values
          --range-rounds N            For a page with a windowed collection: scroll it screen
                                      by screen from the first to the last N times, timing
                                      each load_range (default 0)
          --memory-cycles N           Open-type-retire-close cycles sampled (default 5)
          --memory-samples N          Samples per memory phase, 100 ms apart (default 10)
          --idle-retirements N        Helpers left to retire after 30 s idle (default 2)
          --settle-ms N               Quiet time between samples (default 300)
          --machine-idle yes|no|unknown
                                      Whether nothing else ran, recorded with the results
          --note TEXT                 Anything else about the run
          --git-revision SHA          The revision measured

        authority checks the Host's access decisions for the fixture instead:
        install review and disclosure, an update's inherited grants, a
        denied Insert, Accessibility off and a revocation with the view open:
          --fixture PATH              Plugin package to install and open
          --update-to PATH            A later version of it to update to

        app-footprint samples a running Spinnet app instead:
          --host-name NAME            Host process name (default SpinnetHost)
          --host-pid PID              The Host's process ID, when more than one runs
          --helper-name NAME          Helper process name (default SpinnetPluginHelper)
          --memory-samples N          Samples per phase, 100 ms apart (default 20)
        """

    struct UsageError: Error, CustomStringConvertible {
        let description: String
    }

    init(arguments: [String]) throws {
        var remaining = arguments[...]
        var sawMemorySamples = false
        func value(for flag: String) throws -> String {
            guard let next = remaining.popFirst() else { throw UsageError(description: "\(flag) needs a value") }
            return next
        }
        func count(for flag: String, minimum: Int = 0) throws -> Int {
            let text = try value(for: flag)
            guard let number = Int(text), number >= minimum else {
                throw UsageError(description: "\(flag) needs a whole number of at least \(minimum), not \(text)")
            }
            return number
        }
        // `--quick` sets smaller counts first, wherever it is written, so a
        // count given beside it is kept.
        if arguments.contains("--quick") {
            openSamples = 5
            eventSamples = 5
            typingSamples = 5
            memoryCycles = 1
            idleRetirements = 0
        }
        while let argument = remaining.popFirst() {
            switch argument {
            case "app-footprint": mode = .appFootprint
            case "authority": mode = .authority
            case "--update-to": updateURL = URL(fileURLWithPath: try value(for: argument), isDirectory: true)
            case "--helper": helperURL = URL(fileURLWithPath: try value(for: argument))
            case "--fixture": fixtureURL = URL(fileURLWithPath: try value(for: argument), isDirectory: true)
            case "--output": outputURL = URL(fileURLWithPath: try value(for: argument), isDirectory: true)
            case "--quick": break
            case "--open-samples": openSamples = try count(for: argument)
            case "--event-samples": eventSamples = try count(for: argument)
            case "--typing-samples": typingSamples = try count(for: argument)
            case "--keystroke-intervals":
                let text = try value(for: argument)
                let parts = text.split(separator: ",", omittingEmptySubsequences: false)
                let intervals = parts.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                guard !intervals.isEmpty, intervals.count == parts.count, intervals.allSatisfy({ $0 > 0 }) else {
                    throw UsageError(description: "--keystroke-intervals needs milliseconds such as 50,160, not \(text)")
                }
                keystrokeIntervals = intervals
            case "--memory-cycles": memoryCycles = try count(for: argument)
            case "--memory-queries": memoryQueries = try count(for: argument, minimum: 1)
            case "--field": pageField = try value(for: argument)
            case "--range-rounds": rangeRounds = try count(for: argument)
            case "--queries":
                let text = try value(for: argument)
                let list = text.split(separator: "|").map(String.init).filter { !$0.isEmpty }
                guard !list.isEmpty else { throw UsageError(description: "--queries needs at least one query") }
                queries = list
            case "--event-query":
                eventQuery = try value(for: argument)
                guard !(eventQuery ?? "").isEmpty else { throw UsageError(description: "--event-query needs text") }
            case "--memory-samples":
                memorySamples = try count(for: argument, minimum: 1)
                sawMemorySamples = true
            case "--idle-retirements": idleRetirements = try count(for: argument)
            case "--settle-ms": settleMilliseconds = try count(for: argument)
            case "--machine-idle":
                machineIdle = try value(for: argument)
                guard ["yes", "no", "unknown"].contains(machineIdle) else {
                    throw UsageError(description: "--machine-idle is yes, no or unknown")
                }
            case "--note": note = try value(for: argument)
            case "--git-revision": gitRevision = try value(for: argument)
            case "--host-name": hostProcessName = try value(for: argument)
            case "--helper-name": helperProcessName = try value(for: argument)
            case "--host-pid":
                let text = try value(for: argument)
                guard let pid = Int32(text), pid > 0 else {
                    throw UsageError(description: "--host-pid needs a positive 32-bit process ID, not \(text)")
                }
                hostProcessID = pid
            case "-h", "--help": throw UsageError(description: "")
            default: throw UsageError(description: "Unknown argument \(argument)")
            }
        }
        if mode == .appFootprint, !sawMemorySamples { memorySamples = 20 }
    }
}
