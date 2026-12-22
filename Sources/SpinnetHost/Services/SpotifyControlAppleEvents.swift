import Foundation
import Carbon
import SpinnetCore

/// Fixed dictionary events, addressed to an already-running process. All sends
/// share one monotonic deadline; no script, launch or transport retry. Only the
/// value just set is read again, a few times, until Spotify reports it.
struct SpotifyControlAppleEvents {
    typealias Send = (NSAppleEventDescriptor, TimeInterval) throws -> NSAppleEventDescriptor
    private let target: NSAppleEventDescriptor
    private let send: Send
    private let now: () -> TimeInterval
    private enum ObservationUnavailable: Error { case deadlineBeforeSend, deadlineAfterSend, malformed }

    init(target: NSAppleEventDescriptor,
         send: @escaping Send = { event, timeout in
             try event.sendEvent(options: [.waitForReply, .neverInteract, .init(rawValue: UInt(kAEDontReconnect))], timeout: timeout)
         }, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.target = target; self.send = send; self.now = now
    }

    func perform(_ request: AppleEventRequest) throws -> JSONValue {
        guard request.bundleID == SpotifyPlayback.bundleID,
              SpotifyControls.operationNames.contains(request.handler) else {
            throw PluginHostServiceError.externalAppOperationUnsupported(localized("Unsupported Spotify control"))
        }
        let key = request.handler == "set_volume" ? "volume" : "delta"
        _ = try SpotifyControls.integerArgument(operation: request.handler,
            arguments: request.integerArgument.map { [key: .number(Double($0))] } ?? [:])
        guard try request.argument == SpotifyControls.textArgument(operation: request.handler,
            arguments: ["uri": .string(request.argument)]) else {
            throw PluginHostServiceError.externalAppOperationUnsupported(localized("Unsupported Spotify control"))
        }
        let deadline = now() + 3
        do {
            switch request.handler {
            case "play_pause":
                _ = try event(eventClass: 0x73706679, eventID: 0x506c5073, deadline: deadline)
                return .null
            case "play_track":
                _ = try event(eventClass: 0x73706679, eventID: 0x50437478,
                    property: NSAppleEventDescriptor(string: request.argument), deadline: deadline)
                return .null
            case "toggle_shuffle": return .object(["shuffling": .bool(try toggle(0x70536875, deadline: deadline))])
            case "toggle_repeat": return .object(["repeating": .bool(try toggle(0x70526570, deadline: deadline))])
            case "adjust_position":
                let target = min(604800, max(0, try position(deadline: deadline) + Double(request.integerArgument!)))
                try set(0x70506f73, to: NSAppleEventDescriptor(double: target), deadline: deadline)
                return .object(["position": .number(try settled(deadline: deadline, read: position) { abs($0 - target) < 2 })])
            case "next_checked": return try nextChecked(deadline: deadline)
            case "set_volume", "adjust_volume":
                let target: Int
                if request.handler == "adjust_volume" {
                    target = min(100, max(0, try volume(deadline: deadline) + request.integerArgument!))
                } else { target = request.integerArgument! }
                try set(0x70566f6c, to: NSAppleEventDescriptor(int32: Int32(target)), deadline: deadline)
                // Spotify may round a volume it was given by one.
                return .object(["volume": .number(Double(try settled(deadline: deadline, read: volume) { abs($0 - target) <= 1 }))])
            default: return .object(["volume": .number(Double(try volume(deadline: deadline)))])
            }
        } catch is ObservationUnavailable {
            throw PluginHostServiceError.failed("Spotify did not return a valid answer within the 3-second control deadline")
        }
    }

    private func get(_ code: OSType, deadline: TimeInterval) throws -> NSAppleEventDescriptor {
        try event(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
            property: Self.property(code), deadline: deadline)
    }

    private func set(_ code: OSType, to value: NSAppleEventDescriptor, deadline: TimeInterval) throws {
        _ = try event(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAESetData),
            property: Self.property(code), value: value, deadline: deadline)
    }

    /// Reverses a Spotify switch and returns what Spotify then reports.
    private func toggle(_ code: OSType, deadline: TimeInterval) throws -> Bool {
        let target = try !flag(code, deadline: deadline)
        try set(code, to: NSAppleEventDescriptor(boolean: target), deadline: deadline)
        return try settled(deadline: deadline, read: { try flag(code, deadline: $0) }) { $0 == target }
    }

    /// Spotify reports a new value about 0.13 seconds after accepting it, and
    /// the old one until then. Reads up to five times and returns the last.
    private func settled<Value>(deadline: TimeInterval, read: (TimeInterval) throws -> Value,
                                until isExpected: (Value) -> Bool) throws -> Value {
        var value = try read(deadline)
        for _ in 0..<4 where !isExpected(value) {
            guard deadline - now() > 0.1 else { break }
            Thread.sleep(forTimeInterval: 0.1)
            value = try read(deadline)
        }
        return value
    }

    private func flag(_ code: OSType, deadline: TimeInterval) throws -> Bool {
        let answer = try get(code, deadline: deadline)
        guard [DescType(typeBoolean), DescType(typeTrue), DescType(typeFalse)].contains(answer.descriptorType) else {
            throw ObservationUnavailable.malformed
        }
        return answer.booleanValue
    }

    private func position(deadline: TimeInterval) throws -> Double {
        let answer = try get(0x70506f73, deadline: deadline)
        guard [DescType(typeIEEE64BitFloatingPoint), DescType(typeIEEE32BitFloatingPoint), DescType(typeSInt32)].contains(answer.descriptorType),
              answer.doubleValue.isFinite, answer.doubleValue >= 0 else { throw ObservationUnavailable.malformed }
        return min(answer.doubleValue, 604800)
    }

    private func volume(deadline: TimeInterval) throws -> Int {
        let answer = try get(0x70566f6c, deadline: deadline)
        guard [DescType(typeSInt16), DescType(typeSInt32), DescType(typeSInt64)].contains(answer.descriptorType),
              let text = answer.stringValue, let value = Int(text), (0...100).contains(value) else {
            throw ObservationUnavailable.malformed
        }
        return value
    }

    private func nextChecked(deadline: TimeInterval) throws -> JSONValue {
        func result(_ value: String) -> JSONValue { .object(["outcome": .string(value)]) }
        let state = try get(0x70506c53, deadline: deadline)
        guard state.descriptorType == DescType(typeEnumerated) else { throw ObservationUnavailable.malformed }
        if state.enumCodeValue == 0x6b505353 { return result("stopped") }
        guard [OSType(0x6b505350), OSType(0x6b505370)].contains(state.enumCodeValue) else { throw ObservationUnavailable.malformed }
        guard let before = try trackID(deadline: deadline) else { return result("no_current_track") }
        do {
            _ = try event(eventClass: 0x73706679, eventID: 0x4e657874, deadline: deadline)
        } catch ObservationUnavailable.deadlineAfterSend { return result("unconfirmed") }
        catch let error as NSError where error.code == -1712 { return result("unconfirmed") }
        // Spotify can publish its new track after acknowledging Next. Observe
        // once after a short fixed grace period, only inside the same budget.
        guard deadline - now() > 0.15 else { return result("unconfirmed") }
        Thread.sleep(forTimeInterval: 0.15)
        do {
            guard let after = try trackID(deadline: deadline) else { return result("unconfirmed") }
            return result(before == after ? "unconfirmed" : "changed")
        } catch is ObservationUnavailable { return result("unconfirmed") }
        catch let error as NSError where error.code == -1712 { return result("unconfirmed") }
    }

    private func trackID(deadline: TimeInterval) throws -> String? {
        let answer: NSAppleEventDescriptor
        do {
            answer = try event(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
                property: Self.property(0x49442020, container: Self.property(0x7054726b)), deadline: deadline)
        } catch let error as NSError where error.code == -1728 { return nil }
        if answer.descriptorType == DescType(typeNull) || (answer.descriptorType == DescType(typeType) && answer.typeCodeValue == 0x6d736e67) { return nil }
        guard [DescType(typeUnicodeText), DescType(typeUTF8Text), DescType(typeChar)].contains(answer.descriptorType),
              let id = answer.stringValue, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              id.utf8.count <= 2048 else { throw ObservationUnavailable.malformed }
        return id
    }

    private func event(eventClass: AEEventClass, eventID: AEEventID, property: NSAppleEventDescriptor? = nil,
                       value: NSAppleEventDescriptor? = nil, deadline: TimeInterval) throws -> NSAppleEventDescriptor {
        let request = NSAppleEventDescriptor(eventClass: eventClass, eventID: eventID, targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let property { request.setParam(property, forKeyword: AEKeyword(keyDirectObject)) }
        if let value { request.setParam(value, forKeyword: AEKeyword(keyAEData)) }
        let remaining = deadline - now()
        guard remaining > 0 else { throw ObservationUnavailable.deadlineBeforeSend }
        let reply = try send(request, remaining)
        if let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)), error.int32Value != 0 {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(error.int32Value))
        }
        guard now() <= deadline else { throw ObservationUnavailable.deadlineAfterSend }
        return reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) ?? reply
    }

    private static func property(_ code: OSType, container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        let descriptor = NSAppleEventDescriptor.record()
        descriptor.setDescriptor(NSAppleEventDescriptor(typeCode: OSType(cProperty)), forKeyword: AEKeyword(keyAEDesiredClass))
        descriptor.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        descriptor.setDescriptor(NSAppleEventDescriptor(typeCode: code), forKeyword: AEKeyword(keyAEKeyData))
        descriptor.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return descriptor.coerce(toDescriptorType: DescType(typeObjectSpecifier))!
    }
}
