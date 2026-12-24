import Foundation
import Darwin

/// Owns one confined runner and keeps its input open until the process exits.
public enum AppScriptRunnerProcess {
    public static func run(executable: URL, header: AppScriptRunnerHeader, request: AppScriptRunnerRequest,
                           control: ActionExecutionControl) throws -> JSONValue {
        try control.check()
        let headerData = try JSONEncoder().encode(header)
        let requestData = try JSONEncoder().encode(request)
        guard headerData.count <= 8192, requestData.count <= 1024 * 1024 else {
            throw PluginHostServiceError.invalidInput("App Script request exceeds its size limit")
        }
        let process = Process()
        let input = Pipe().throwingOnBrokenPipe(), output = Pipe()
        process.executableURL = executable
        process.environment = [:]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let terminationLock = NSLock()
        func terminate() {
            terminationLock.lock()
            defer { terminationLock.unlock() }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            while process.isRunning { Thread.sleep(forTimeInterval: 0.001) }
        }
        try control.startRunner(start: { try process.run() }, terminate: terminate)
        let timeout = DispatchWorkItem { control.stop(.timedOut) }
        DispatchQueue.global().asyncAfter(deadline: .now() + max(0, control.deadline - ProcessInfo.processInfo.systemUptime), execute: timeout)
        let monitor = PluginHelperResourceMonitor(process: process, sample: PluginHelperResourceSampler.physFootprint,
            schedule: { delay, work in DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: work) },
            limitBytes: 64 * 1024 * 1024, onLimitExceeded: { _ in control.stop(.helperResourceExceeded) })
        monitor.start()
        defer {
            monitor.stop()
            timeout.cancel()
            terminate()
            control.clearRunnerTermination()
            try? input.fileHandleForWriting.close()
        }
        do {
            return try exchange(headerData, requestData, process: process, input: input.fileHandleForWriting,
                                output: output.fileHandleForReading, control: control)
        } catch {
            // Stopping the runner breaks its pipes. Report what stopped it.
            try control.check()
            throw error
        }
    }

    private static func exchange(_ header: Data, _ request: Data, process: Process, input: FileHandle,
                                 output: FileHandle, control: ActionExecutionControl) throws -> JSONValue {
        try input.write(contentsOf: header + Data([10]))
        guard try PluginRuntimeProtocol.readFrame(from: output, label: "App Script acknowledgement", maximumBytes: 16) == Data("ready".utf8) else {
            throw PluginHostServiceError.failed("App Script sandbox could not be entered")
        }
        try control.check()
        try input.write(contentsOf: request + Data([10]))
        guard let frame = try PluginRuntimeProtocol.readFrame(from: output, label: "App Script answer", maximumBytes: 512 * 1024),
              frame.count <= 512 * 1024,
              try PluginRuntimeProtocol.readFrame(from: output, label: "App Script answer", maximumBytes: 512 * 1024) == nil else {
            throw PluginHostServiceError.failed("App Script runner returned an invalid answer")
        }
        while process.isRunning { Thread.sleep(forTimeInterval: 0.001) }
        try control.check()
        let answer = try JSONDecoder().decode(AppScriptRunnerAnswer.self, from: frame)
        if let message = answer.message {
            if let number = answer.number { throw PluginHostServiceError.appScriptFailed(number: number, message: message) }
            throw PluginHostServiceError.failed(message)
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0, let result = answer.result else {
            throw PluginHostServiceError.failed("App Script runner ended unexpectedly")
        }
        return result
    }
}
