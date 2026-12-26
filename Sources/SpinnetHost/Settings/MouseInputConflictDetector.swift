import AppKit

struct MouseInputConflict: Identifiable, Equatable {
    let id: String
    let applicationName: String
    let guidance: String
}

struct RunningApplicationIdentity: Equatable {
    let bundleIdentifier: String?
    let localizedName: String?
}

struct MouseInputConflictDefinition {
    let id: String
    let applicationName: String
    let bundleIdentifiers: Set<String>
    let processNames: Set<String>
    let guidance: String
}

enum MouseButtonUse: Hashable {
    case click, hold, drag, scroll, other
}

struct MouseInputConflictDetector {
    private static let macMouseFixID = "mac-mouse-fix"

    static var knownDrivers: [MouseInputConflictDefinition] { [
        MouseInputConflictDefinition(
            id: macMouseFixID,
            applicationName: "Mac Mouse Fix", // Not localized: an app or process name
            bundleIdentifiers: [
                "com.nuebling.mac-mouse-fix",
                "com.nuebling.mac-mouse-fix.helper"
            ],
            processNames: ["Mac Mouse Fix", "Mac Mouse Fix Helper"], // Not localized: an app or process name
            guidance: localized("Keep the Click action in Mac Mouse Fix and set “Hold for” in Open Menu for long presses. If the Menu does not open, restart Spinnet after Mac Mouse Fix or remove overlapping assignments.")
        ),
        MouseInputConflictDefinition(
            id: "better-touch-tool",
            applicationName: "BetterTouchTool", // Not localized: an app or process name
            bundleIdentifiers: [],
            processNames: ["BetterTouchTool"], // Not localized: an app or process name
            guidance: localized("Remove Normal Mouse triggers for the same button, including click, long-press, drag, drawing, and scroll combinations.")
        ),
        MouseInputConflictDefinition(
            id: "steer-mouse",
            applicationName: "SteerMouse", // Not localized: an app or process name
            bundleIdentifiers: [],
            processNames: ["SteerMouse"], // Not localized: an app or process name
            guidance: localized("Clear the same button and any chord containing it from global, per-application, and per-mouse profiles.")
        ),
        MouseInputConflictDefinition(
            id: "logi-options-plus",
            applicationName: "Logi Options+", // Not localized: an app or process name
            bundleIdentifiers: [],
            processNames: ["Logi Options+", "Logi Options Plus"], // Not localized: an app or process name
            guidance: localized("Remove actions and gestures from the same button, or configure the device to emit an unmodified native mouse button.")
        ),
        MouseInputConflictDefinition(
            id: "linear-mouse",
            applicationName: "LinearMouse", // Not localized: an app or process name
            bundleIdentifiers: ["com.lujjjh.LinearMouse"],
            processNames: ["LinearMouse"], // Not localized: an app or process name
            guidance: localized("Remove the same button action from every matching device and application scheme; scrolling and pointer adjustments can remain enabled.")
        )
    ] }

    var runningApplications: () -> [RunningApplicationIdentity] = {
        NSWorkspace.shared.runningApplications.map {
            RunningApplicationIdentity(
                bundleIdentifier: $0.bundleIdentifier,
                localizedName: $0.localizedName
            )
        }
    }
    var macMouseFixConfigurationData: () -> Data? = {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.nuebling.mac-mouse-fix/config.plist") // Not localized: a file path or saved key
        return try? Data(contentsOf: url)
    }

    func detect(mouseButton: Int, openingDelay: TimeInterval) -> [MouseInputConflict] {
        let uses = macMouseFixConfigurationData().map(Self.macMouseFixUses(from:)) ?? [:]
        // Listing running Apps asks every one of them for its name: only
        // when Mac Mouse Fix claims the button is there anything to match.
        guard uses[mouseButton]?.isEmpty == false else { return [] }
        return Self.detect(
            runningApplications: runningApplications(),
            mouseButton: mouseButton,
            openingDelay: openingDelay,
            macMouseFixUses: uses
        )
    }

    static func detect(
        runningApplications: [RunningApplicationIdentity],
        mouseButton: Int,
        openingDelay: TimeInterval,
        macMouseFixUses: [Int: Set<MouseButtonUse>],
        definitions: [MouseInputConflictDefinition] = knownDrivers
    ) -> [MouseInputConflict] {
        guard let uses = macMouseFixUses[mouseButton], !uses.isEmpty,
              let definition = definitions.first(where: { $0.id == macMouseFixID }),
              runningApplications.contains(where: { application in
                  application.bundleIdentifier.map(definition.bundleIdentifiers.contains) == true
                      || application.localizedName.map(definition.processNames.contains) == true
              }) else {
            return []
        }
        let guidance: String
        if openingDelay > 0 {
            guard uses != [.click] else { return [] }
            guidance = macMouseFixDelayedGuidance(mouseButton: mouseButton, uses: uses)
        } else {
            guidance = definition.guidance
        }
        return [MouseInputConflict(
            id: definition.id,
            applicationName: definition.applicationName,
            guidance: guidance
        )]
    }

    private static func macMouseFixDelayedGuidance(mouseButton: Int, uses: Set<MouseButtonUse>) -> String {
        let button = MouseTriggerButton.displayName(for: mouseButton)
        var actions: [String] = []
        if uses.contains(.hold) { actions.append(localized("hold actions")) }
        if uses.contains(.drag) { actions.append(localized("hold-and-drag")) }
        if uses.contains(.scroll) { actions.append(localized("hold-and-scroll")) }
        if uses.contains(.other) { actions.append(localized("other button assignments")) }
        let actionList = actions.formatted(.list(type: .and).locale(HostLocalization.locale))
        if uses.contains(.click) {
            return localized("Mac Mouse Fix uses \(button) for \(actionList). Those assignments stop working while this button is set to open the Menu in Spinnet. Quick clicks still work.")
        }
        return localized("Mac Mouse Fix uses \(button) for \(actionList). Those assignments stop working while this button is set to open the Menu in Spinnet.")
    }

    static func macMouseFixUses(from data: Data) -> [Int: Set<MouseButtonUse>] {
        guard let root = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) as? [String: Any],
        let constants = root["Constants"] as? [String: Any], // Not localized: a file path or saved key
        integer(from: constants["configVersion"]) == 24,
        let general = root["General"] as? [String: Any], // Not localized: a file path or saved key
        general["buttonKillSwitch"] as? Bool != true,
        let remaps = root["Remaps"] as? [[String: Any]] else { // Not localized: a file path or saved key
            return [:]
        }

        var usesByButton: [Int: Set<MouseButtonUse>] = [:]
        for remap in remaps {
            let trigger = remap["trigger"]
            if let buttonTrigger = trigger as? [String: Any],
               let oneBasedButton = integer(from: buttonTrigger["button"]),
               oneBasedButton >= 3 {
                let use: MouseButtonUse
                switch buttonTrigger["duration"] as? String {
                case "click": use = .click
                case "hold": use = .hold
                default: use = .other
                }
                usesByButton[oneBasedButton - 1, default: []].insert(use)
            }
            if let modifiers = remap["modifiers"] as? [String: Any],
               let buttonModifiers = modifiers["buttonModifiers"] as? [[String: Any]] {
                let use: MouseButtonUse
                switch trigger as? String {
                case "dragTrigger": use = .drag
                case "scrollTrigger": use = .scroll
                default: use = .other
                }
                for modifier in buttonModifiers {
                    if let oneBasedButton = integer(from: modifier["button"]),
                       oneBasedButton >= 3 {
                        usesByButton[oneBasedButton - 1, default: []].insert(use)
                    }
                }
            }
        }
        return usesByButton
    }

    private static func integer(from value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }
}
