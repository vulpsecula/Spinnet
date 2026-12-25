import Foundation
import Carbon
import OSAKit
import Darwin
import SpinnetCore

@_silgen_name("sandbox_init")
private func enterSandbox(_ profile: UnsafePointer<CChar>, _ flags: UInt64, _ error: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32

private enum RunnerError: Error {
    case invalid(String)
}

private func code(_ text: String) -> UInt32 {
    text.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
}

private func descriptor(_ value: JSONValue) throws -> NSAppleEventDescriptor {
    switch value {
    case .null: return NSAppleEventDescriptor(typeCode: code("msng"))
    case .bool(let value): return NSAppleEventDescriptor(boolean: value)
    case .number(let value): return NSAppleEventDescriptor(double: value)
    case .string(let value): return NSAppleEventDescriptor(string: value)
    case .array(let values):
        let list = NSAppleEventDescriptor.list()
        for (index, value) in values.enumerated() {
            list.insert(try descriptor(value), at: index + 1)
        }
        return list
    case .object(let fields):
        let record = NSAppleEventDescriptor.record()
        let list = NSAppleEventDescriptor.list()
        for (index, key) in fields.keys.sorted().enumerated() {
            list.insert(NSAppleEventDescriptor(string: key), at: index * 2 + 1)
            list.insert(try descriptor(fields[key]!), at: index * 2 + 2)
        }
        record.setDescriptor(list, forKeyword: code("usrf"))
        return record
    }
}

private func value(_ descriptor: NSAppleEventDescriptor, depth: Int = 0) throws -> JSONValue {
    guard depth <= 32 else { throw RunnerError.invalid("App Script result exceeds 32 levels") }
    switch descriptor.descriptorType {
    case code("null"), code("msng"): return .null
    case code("type") where descriptor.typeCodeValue == code("msng"): return .null
    case code("bool"), code("true"), code("fals"): return .bool(descriptor.booleanValue)
    case code("shor"), code("long"), code("comp"), code("magn"), code("sing"), code("doub"), code("exte"):
        let number = descriptor.doubleValue
        guard number.isFinite else { throw RunnerError.invalid("App Script returned a non-finite number") }
        return .number(number)
    case code("TEXT"), code("utxt"), code("utf8"), code("ut16"), code("STXT"):
        guard let text = descriptor.stringValue else { throw RunnerError.invalid("App Script text is unreadable") }
        return .string(text)
    case code("ldt "):
        guard let date = descriptor.dateValue else { throw RunnerError.invalid("App Script date is unreadable") }
        return .string(ISO8601DateFormatter().string(from: date))
    case code("alis"), code("furl"), code("fsrf"):
        guard let url = descriptor.fileURLValue else { throw RunnerError.invalid("App Script file reference is unreadable") }
        return .string(url.path)
    case code("list"):
        return .array(try (0..<descriptor.numberOfItems).map { index in
            guard let item = descriptor.atIndex(index + 1) else { throw RunnerError.invalid("App Script list is unreadable") }
            return try value(item, depth: depth + 1)
        })
    case code("reco"):
        if descriptor.numberOfItems == 0 { return .object([:]) }
        guard descriptor.numberOfItems == 1, let fields = descriptor.forKeyword(code("usrf")),
              fields.numberOfItems % 2 == 0 else {
            throw RunnerError.invalid("Return records with user-defined keys, for example |name|")
        }
        var result: [String: JSONValue] = [:]
        for index in stride(from: 1, through: fields.numberOfItems, by: 2) {
            guard let key = fields.atIndex(index)?.stringValue, let item = fields.atIndex(index + 1), result[key] == nil else {
                throw RunnerError.invalid("App Script record is unreadable")
            }
            result[key] = try value(item, depth: depth + 1)
        }
        return .object(result)
    default: throw RunnerError.invalid("Return an App object's properties instead of the object")
    }
}

private func sandbox(_ header: AppScriptRunnerHeader) throws {
    // The sandbox compares real paths, so a link must be followed here.
    guard AppScriptDeclaration.validBundleID(header.bundleID), !RefusedApps.contains(header.bundleID),
          header.appPath.hasPrefix("/"),
          let resolved = realpath(header.appPath, nil) else {
        throw RunnerError.invalid("Invalid App Script target")
    }
    defer { free(resolved) }
    let appPath = String(cString: resolved)
    guard appPath.hasSuffix(".app"), appPath.utf8.count <= 4096,
          !appPath.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
        throw RunnerError.invalid("Invalid App Script target")
    }
    let path = appPath.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    let profile = """
    (version 1)(deny default)(import "system.sb")(allow file-read-metadata)
    (allow file-read* (subpath "/System")(subpath "/Library/ScriptingAdditions")(subpath "/usr/lib")(subpath "/usr/share"))
    (allow mach-lookup (global-name "com.apple.coreservices.appleevents")(global-name "com.apple.coreservices.launchservicesd")(global-name "com.apple.CoreServices.coreservicesd")(global-name "com.apple.lsd.mapdb")(global-name "com.apple.tccd")(global-name "com.apple.tccd.system"))
    (allow process-info* (target self))
    (allow appleevent-send (appleevent-destination "\(header.bundleID)"))
    (deny file-read* file-read-metadata (regex #"^/.*[.][aA][pP][pP](/.*)?$"))
    (allow file-read* file-read-metadata (subpath "\(path)"))
    """
    guard profile.withCString({ enterSandbox($0, 0, nil) }) == 0 else {
        throw RunnerError.invalid("App Script sandbox could not be entered")
    }
}

private func readLineBounded(_ maximum: Int) throws -> Data {
    guard let frame = try PluginRuntimeProtocol.readFrame(from: .standardInput,
        label: "App Script request", maximumBytes: maximum) else {
        throw RunnerError.invalid("App Script request ended early")
    }
    return frame
}

private func answer(_ answer: AppScriptRunnerAnswer) throws {
    let data = try JSONEncoder().encode(answer)
    guard data.count <= 512 * 1024 else { throw RunnerError.invalid("App Script answer exceeds 512 KiB") }
    try FileHandle.standardOutput.write(contentsOf: data + Data([10]))
}

private func closeInheritedDescriptors() throws {
    let bytes = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, nil, 0)
    guard bytes > 0 else { throw RunnerError.invalid("Inherited descriptors could not be checked") }
    var entries = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride + 16)
    let count = entries.withUnsafeMutableBytes {
        proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
    }
    guard count > 0, Int(count) < entries.count * MemoryLayout<proc_fdinfo>.stride else {
        throw RunnerError.invalid("Inherited descriptors could not be checked")
    }
    for entry in entries.prefix(Int(count) / MemoryLayout<proc_fdinfo>.stride) where entry.proc_fd > STDERR_FILENO {
        close(entry.proc_fd)
    }
}

private var acknowledged = false

private func run() throws {
    try closeInheritedDescriptors()
    let header = try JSONDecoder().decode(AppScriptRunnerHeader.self, from: readLineBounded(8192))
    // Starting AppleScript reads this process's own bundle, and crashes when it
    // cannot. Spinnet ships this runner inside an `.app`, which the sandbox
    // makes unreadable, so look the bundle up first; Core Foundation keeps it.
    _ = CFBundleGetIdentifier(CFBundleGetMainBundle())
    try sandbox(header)
    try FileHandle.standardOutput.write(contentsOf: Data("ready\n".utf8))
    acknowledged = true
    let request = try JSONDecoder().decode(AppScriptRunnerRequest.self, from: readLineBounded(1024 * 1024))
    guard request.source.utf8.count <= 65536, request.arguments.count <= 16,
          request.handler.range(of: #"\A[A-Za-z][A-Za-z0-9_]{0,63}\z"#, options: .regularExpression) != nil else {
        throw RunnerError.invalid("Invalid App Script request")
    }
    Thread.detachNewThread {
        var byte: UInt8 = 0
        _ = Darwin.read(STDIN_FILENO, &byte, 1)
        _exit(1)
    }
    guard let language = OSALanguage(forName: "AppleScript") else {
        throw RunnerError.invalid("AppleScript is unavailable")
    }
    let instance = OSALanguageInstance(language: language)
    let component = instance.componentInstance
    func errorField(_ selector: OSType, _ type: DescType) -> NSAppleEventDescriptor? {
        var detail = AEDesc()
        guard OSAScriptError(component, selector, type, &detail) == noErr else { return nil }
        return NSAppleEventDescriptor(aeDescNoCopy: &detail)
    }
    let source = NSAppleEventDescriptor(string: request.source)
    var context = OSAID(kOSANullScript)
    let compile = OSACompile(component, source.aeDesc, Int32(kOSAModeCompileIntoContext | kOSAModeNeverInteract), &context)
    guard compile == noErr else {
        try answer(.init(message: errorField(OSType(kOSAErrorMessage), DescType(typeUnicodeText))?.stringValue ?? "App Script did not compile"))
        return
    }
    defer { OSADispose(component, context) }
    var handlerNames = AEDesc()
    guard OSAGetHandlerNames(component, 0, context, &handlerNames) == noErr else { throw RunnerError.invalid("App Script handlers are unreadable") }
    let names = NSAppleEventDescriptor(aeDescNoCopy: &handlerNames)
    guard (0..<names.numberOfItems).contains(where: {
              names.atIndex($0 + 1)?.stringValue?.caseInsensitiveCompare(request.handler) == .orderedSame
          }) else { throw RunnerError.invalid("App Script does not declare that handler") }
    let event = NSAppleEventDescriptor(eventClass: code("ascr"), eventID: code("psbr"),
                                       targetDescriptor: NSAppleEventDescriptor.currentProcess(),
                                       returnID: -1, transactionID: 0)
    event.setParam(NSAppleEventDescriptor(string: request.handler.lowercased()), forKeyword: code("snam"))
    event.setParam(try descriptor(.array(request.arguments)), forKeyword: code("----"))
    var resultID = OSAID(kOSANullScript)
    let status = OSAExecuteEvent(component, event.aeDesc, context, Int32(kOSAModeNeverInteract), &resultID)
    guard status == noErr else {
        let number = errorField(OSType(kOSAErrorNumber), DescType(typeSInt32)).map { Int($0.int32Value) } ?? Int(status)
        let message = errorField(OSType(kOSAErrorMessage), DescType(typeUnicodeText))?.stringValue ?? "App Script failed"
        try answer(.init(message: message, number: number))
        return
    }
    defer { OSADispose(component, resultID) }
    var resultDescriptor = AEDesc()
    guard OSACoerceToDesc(component, resultID, DescType(typeWildCard), 0, &resultDescriptor) == noErr else {
        throw RunnerError.invalid("App Script result could not be converted")
    }
    let result = NSAppleEventDescriptor(aeDescNoCopy: &resultDescriptor)
    try answer(.init(result: try value(result)))

}

do {
    try run()
} catch RunnerError.invalid(let message) {
    if acknowledged { try? answer(.init(message: message)) }
    exit(1)
} catch {
    if acknowledged { try? answer(.init(message: "App Script runner failed")) }
    exit(1)
}
