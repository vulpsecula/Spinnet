import Foundation

public final class HostConfigurationStore {
    public let fileURL: URL

    private let fileManager: FileManager

    public init(fileURL: URL, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
    }

    public func load() throws -> HostConfiguration? {
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }

        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode(HostConfiguration.self, from: data)
        } catch let error as ConfigurationError {
            throw error
        } catch {
            throw ConfigurationError.persistence(error.localizedDescription)
        }
    }

    public func save(_ configuration: HostConfiguration) throws {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(configuration)
            let directoryURL = fileURL.deletingLastPathComponent()
            try fileManager.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
        } catch let error as ConfigurationError {
            throw error
        } catch {
            throw ConfigurationError.persistence(error.localizedDescription)
        }
    }
}

public final class HostConfigurationEditor {
    public private(set) var configuration: HostConfiguration

    private let registry: PluginRegistry
    private let resourceAvailability: (ActionConfiguration) -> ActionUnavailableReason?

    public init(
        registry: PluginRegistry,
        configuration: HostConfiguration,
        resourceAvailability: @escaping (ActionConfiguration) -> ActionUnavailableReason? = {
            ActionResourceAvailability.missingReason(for: $0)
        }
    ) {
        self.registry = registry
        self.configuration = configuration
        self.resourceAvailability = resourceAvailability
    }

    public var installedPlugins: InstalledPlugins {
        InstalledPlugins(registry: registry, resourceAvailability: resourceAvailability)
    }

    public func availability(for actionID: ActionID) -> ActionAvailability? {
        guard let action = action(with: actionID) else { return nil }
        return registry.availability(
            for: action,
            resourceAvailability: resourceAvailability
        )
    }

    public func restore(_ configuration: HostConfiguration) {
        self.configuration = configuration
    }

    public func isOverridden(slotAt index: Int, for app: AppBundleIdentifier) -> Bool {
        guard configuration.menu.slots.indices.contains(index) else { return false }
        return configuration.menu.slots[index].appOverrides[app] != nil
    }

    public func emptySlot(at index: Int, for app: AppBundleIdentifier) throws {
        let slot = try arrangedSlot(at: index)
        configuration = try configurationSettingOverride(
            .empty, for: app, at: index, forgetting: slot.appOverrides[app]?.item
        )
    }

    public func resetSlotToDefault(at index: Int, for app: AppBundleIdentifier) throws {
        let slot = try arrangedSlot(at: index)
        guard let override = slot.appOverrides[app] else {
            throw ConfigurationError.invalidMenu("Menu Slot is not overridden for this App")
        }
        configuration = try configurationSettingOverride(nil, for: app, at: index, forgetting: override.item)
    }

    public func removeApp(_ app: AppBundleIdentifier) throws {
        let forgotten = Set(configuration.menu.slots.compactMap { $0.appOverrides[app]?.item }.flatMap(\.boundActionIDs))
        let slots = configuration.menu.slots.map { $0.withOverride(nil, for: app) }
        configuration = try HostConfiguration(
            actions: configuration.actions.filter { !forgotten.contains($0.id) },
            menu: MenuConfiguration(slots: slots)
        )
    }

    public func presentedMenuItem(
        in base: HostConfiguration,
        at index: Int,
        alias: String?,
        icon: MenuItemOwnIcon?,
        iconColor: MenuItemIconColor? = nil,
        for app: AppBundleIdentifier? = nil
    ) throws -> HostConfiguration {
        let materialized = try materialized(base, at: index, for: app).configuration
        var slots = materialized.menu.slots(for: app)
        guard slots.indices.contains(index) else {
            throw ConfigurationError.invalidMenu("Menu Slot index is out of range")
        }
        guard let item = slots[index].item else {
            throw ConfigurationError.invalidMenu("Cannot rename an empty Menu Slot")
        }
        slots[index] = .occupied(item.withAlias(alias).withIcon(icon).withIconColor(iconColor))
        let presented = try HostConfiguration(
            actions: materialized.actions,
            menu: menu(applying: slots, to: materialized.menu, for: app)
        )
        return inheritedWhenUnchanged(presented, from: base, at: index, for: app)
    }

    private func arrangedSlot(at index: Int) throws -> MenuSlotConfiguration {
        guard configuration.menu.slots.indices.contains(index) else {
            throw ConfigurationError.invalidMenu("Menu Slot index is out of range")
        }
        return configuration.menu.slots[index]
    }

    private func configurationSettingOverride(
        _ override: AppSlotOverride?,
        for app: AppBundleIdentifier,
        at index: Int,
        forgetting item: MenuItemConfiguration?
    ) throws -> HostConfiguration {
        let forgotten = Set(item?.boundActionIDs ?? [])
        var slots = configuration.menu.slots
        slots[index] = slots[index].withOverride(override, for: app)
        return try HostConfiguration(
            actions: configuration.actions.filter { !forgotten.contains($0.id) },
            menu: MenuConfiguration(slots: slots)
        )
    }

    private func menu(
        applying edited: [MenuSlotConfiguration],
        to base: MenuConfiguration,
        for app: AppBundleIdentifier?
    ) throws -> MenuConfiguration {
        let resolved = base.slots(for: app)
        guard edited.count == base.slots.count else {
            throw ConfigurationError.invalidMenu("Slots are arranged in the default Menu")
        }
        var slots: [MenuSlotConfiguration] = []
        for (index, slot) in base.slots.enumerated() {
            let item = edited[index].item
            guard let app else {
                slots.append(slot.withItem(item))
                continue
            }
            slots.append(item == resolved[index].item ? slot : slot.withOverride(AppSlotOverride(item: item), for: app))
        }
        return try MenuConfiguration(slots: slots)
    }

    private func materialized(
        _ base: HostConfiguration,
        at index: Int,
        for app: AppBundleIdentifier?
    ) throws -> (configuration: HostConfiguration, copiedIDs: [ActionID: ActionID]) {
        guard let app, base.menu.slots.indices.contains(index) else { return (base, [:]) }
        let slot = base.menu.slots[index]
        guard slot.appOverrides[app] == nil, let item = slot.item else { return (base, [:]) }
        let actions = Dictionary(uniqueKeysWithValues: base.actions.map { ($0.id, $0) })
        var copiedIDs: [ActionID: ActionID] = [:]
        var copies: [ActionConfiguration] = []
        for actionID in item.boundActionIDs {
            guard let action = actions[actionID] else { continue }
            let copy = try action.with(id: ActionID(UUID().uuidString))
            copiedIDs[actionID] = copy.id
            copies.append(copy)
        }
        let copied: (ActionID) -> ActionID = { copiedIDs[$0] ?? $0 }
        let override = try MenuItemConfiguration(
            primaryActionID: copied(item.primaryActionID),
            alternateActionIDs: item.alternateActionIDs.map(copied),
            disabledAlternateActionIDs: item.disabledAlternateActionIDs.map(copied),
            alternateActionOrder: item.alternateActionOrder.map(copied),
            alias: item.alias,
            icon: item.icon,
            iconColor: item.iconColor
        )
        var slots = base.menu.slots
        slots[index] = slot.withOverride(.item(override), for: app)
        let materialized = try HostConfiguration(actions: base.actions + copies, menu: MenuConfiguration(slots: slots))
        return (materialized, copiedIDs)
    }

    private func inheritedWhenUnchanged(
        _ edited: HostConfiguration,
        from base: HostConfiguration,
        at index: Int,
        for app: AppBundleIdentifier?
    ) -> HostConfiguration {
        guard let app, base.menu.slots.indices.contains(index), edited.menu.slots.indices.contains(index),
              base.menu.slots[index].appOverrides[app] == nil,
              let inherited = base.menu.slots[index].item,
              case .item(let override)? = edited.menu.slots[index].appOverrides[app],
              Self.menuItem(override, in: edited, matches: inherited, in: base) else { return edited }
        return base
    }

    private static func menuItem(
        _ item: MenuItemConfiguration,
        in configuration: HostConfiguration,
        matches other: MenuItemConfiguration,
        in otherConfiguration: HostConfiguration
    ) -> Bool {
        let ids = item.boundActionIDs
        let otherIDs = other.boundActionIDs
        guard item.alias == other.alias, item.icon == other.icon, item.iconColor == other.iconColor, ids.count == otherIDs.count else { return false }
        var mapping: [ActionID: ActionID] = [:]
        for (id, otherID) in zip(ids, otherIDs) {
            guard let action = configuration.actions.first(where: { $0.id == id }),
                  let otherAction = otherConfiguration.actions.first(where: { $0.id == otherID }),
                  action.doesTheSame(as: otherAction) else { return false }
            mapping[id] = otherID
        }
        let mapped: (ActionID) -> ActionID = { mapping[$0] ?? $0 }
        return mapped(item.primaryActionID) == other.primaryActionID
            && item.alternateActionIDs.map(mapped) == other.alternateActionIDs
            && item.disabledAlternateActionIDs.map(mapped) == other.disabledAlternateActionIDs
            && item.alternateActionOrder.map(mapped) == other.alternateActionOrder
    }

    private func editingMenuItem<T>(
        at index: Int,
        for app: AppBundleIdentifier?,
        keepsChanges: Bool,
        _ edit: ([ActionID: ActionID]) throws -> T
    ) throws -> T {
        let original = configuration
        let materialized = try materialized(original, at: index, for: app)
        configuration = materialized.configuration
        do {
            let result = try edit(materialized.copiedIDs)
            if !keepsChanges { configuration = original }
            return result
        } catch {
            configuration = original
            throw error
        }
    }

    public func configuredMenuItem(
        at index: Int,
        pluginID: PluginID,
        primaryCommandID: CommandID,
        alternateCommandIDs: [CommandID] = [],
        inputs: [CommandID: JSONValue] = [:],
        alternateCommandOrder: [CommandID]? = nil,
        replacingEmptySlot: Bool = false,
        replacingMenuItem: Bool = false,
        preserveUnselectedAlternates: Bool = false,
        for app: AppBundleIdentifier? = nil
    ) throws -> HostConfiguration {
        let requestedAlternateOrder = alternateCommandOrder ?? alternateCommandIDs
        let selectedAlternateIDs = Set(alternateCommandIDs)
        guard requestedAlternateOrder.count == Set(requestedAlternateOrder).count,
              !requestedAlternateOrder.contains(primaryCommandID),
              selectedAlternateIDs.isSubset(of: Set(requestedAlternateOrder)) else {
            throw ConfigurationError.invalidMenu("Alternate Command order is invalid")
        }
        guard configuration.menu.slots.indices.contains(index) else {
            throw ConfigurationError.invalidMenu("Menu Item index is out of range")
        }
        let original = configuration
        let configured = try editingMenuItem(at: index, for: app, keepsChanges: false) { _ in
            try configuredEditableMenuItem(
                at: index,
                pluginID: pluginID,
                primaryCommandID: primaryCommandID,
                alternateCommandIDs: alternateCommandIDs,
                inputs: inputs,
                alternateCommandOrder: requestedAlternateOrder,
                replacingEmptySlot: replacingEmptySlot,
                replacingMenuItem: replacingMenuItem,
                preserveUnselectedAlternates: preserveUnselectedAlternates,
                app: app
            )
        }
        return inheritedWhenUnchanged(configured, from: original, at: index, for: app)
    }

    private func configuredEditableMenuItem(
        at index: Int,
        pluginID: PluginID,
        primaryCommandID: CommandID,
        alternateCommandIDs: [CommandID],
        inputs: [CommandID: JSONValue],
        alternateCommandOrder requestedAlternateOrder: [CommandID],
        replacingEmptySlot: Bool,
        replacingMenuItem: Bool,
        preserveUnselectedAlternates: Bool,
        app: AppBundleIdentifier?
    ) throws -> HostConfiguration {
        if replacingMenuItem, let replacedItem = configuration.menu.slots(for: app)[index].item {
            let replacedActionIDs = Set(replacedItem.boundActionIDs)
            var slots = configuration.menu.slots(for: app)
            slots[index] = .empty
            try replaceConfiguration(
                actions: configuration.actions.filter { !replacedActionIDs.contains($0.id) },
                editedSlots: slots,
                for: app
            )
            return try configuredEmptyMenuItem(
                at: index,
                pluginID: pluginID,
                primaryCommandID: primaryCommandID,
                alternateCommandIDs: alternateCommandIDs,
                alternateCommandOrder: requestedAlternateOrder,
                inputs: inputs,
                app: app
            )
        }
        guard let existingItem = configuration.menu.slots(for: app)[index].item else {
            guard replacingEmptySlot else {
                throw ConfigurationError.invalidMenu("Menu Slot is empty")
            }
            return try configuredEmptyMenuItem(
                at: index,
                pluginID: pluginID,
                primaryCommandID: primaryCommandID,
                alternateCommandIDs: alternateCommandIDs,
                alternateCommandOrder: requestedAlternateOrder,
                inputs: inputs,
                app: app
            )
        }

        return try configuredExistingMenuItem(
            at: index,
            existingItem: existingItem,
            pluginID: pluginID,
            primaryCommandID: primaryCommandID,
            alternateCommandIDs: alternateCommandIDs,
            alternateCommandOrder: requestedAlternateOrder,
            inputs: inputs,
            preserveUnselectedAlternates: preserveUnselectedAlternates,
            app: app
        )
    }

    private func configuredExistingMenuItem(
        at index: Int,
        existingItem: MenuItemConfiguration,
        pluginID: PluginID,
        primaryCommandID: CommandID,
        alternateCommandIDs: [CommandID],
        alternateCommandOrder: [CommandID],
        inputs: [CommandID: JSONValue],
        preserveUnselectedAlternates: Bool,
        app: AppBundleIdentifier?
    ) throws -> HostConfiguration {
        let selectedAlternateIDs = Set(alternateCommandIDs)
        let orderedSelectedAlternateIDs = alternateCommandOrder.filter(selectedAlternateIDs.contains)
        guard Set(orderedSelectedAlternateIDs) == selectedAlternateIDs else {
            throw ConfigurationError.invalidMenu("Alternate Command order is incomplete")
        }
        let selectedCommandIDs = [primaryCommandID] + orderedSelectedAlternateIDs
        guard Set(selectedCommandIDs).count == selectedCommandIDs.count else {
            throw ConfigurationError.invalidMenu("A Command is selected more than once")
        }
        guard inputs.keys.allSatisfy(selectedCommandIDs.contains) else {
            throw ConfigurationError.invalidAction(
                "Configuration input references an unselected Command"
            )
        }

        let oldActionIDs = Set(existingItem.boundActionIDs)
        let oldActions = configuration.actions.filter { oldActionIDs.contains($0.id) }
        let presetInputs = registry.menuItemPreset(for: pluginID)?.declaration.defaultInputs ?? [:]
        var existingActionsByCommandID: [CommandID: ActionConfiguration] = [:]
        for action in oldActions where action.pluginID == pluginID {
            existingActionsByCommandID[action.commandID] = action
        }

        let newActions = try makeActions(
            selectedCommandIDs: selectedCommandIDs,
            pluginID: pluginID,
            inputs: inputs,
            fallbackInputs: presetInputs,
            existingActionsByCommandID: existingActionsByCommandID
        )

        let newActionsByCommandID = Dictionary(
            uniqueKeysWithValues: newActions.map { ($0.commandID, $0) }
        )
        var retainedActions: [ActionConfiguration] = []
        var enabledAlternateActionIDs: [ActionID] = []
        var disabledAlternateActionIDs: [ActionID] = []
        var alternateActionOrder: [ActionID] = []
        var representedCommandIDs = Set<CommandID>()

        for commandID in alternateCommandOrder where commandID != primaryCommandID {
            if let action = newActionsByCommandID[commandID] {
                alternateActionOrder.append(action.id)
                enabledAlternateActionIDs.append(action.id)
                representedCommandIDs.insert(commandID)
                continue
            }
            guard preserveUnselectedAlternates,
                  let action = existingActionsByCommandID[commandID] else { continue }
            alternateActionOrder.append(action.id)
            disabledAlternateActionIDs.append(action.id)
            retainedActions.append(action)
            representedCommandIDs.insert(commandID)
        }

        if preserveUnselectedAlternates {
            // Keep an old Alternate whose Command is no longer surfaced by
            // the current manifest at the end of the editor order. This makes
            // stale configuration recoverable instead of silently deleting it.
            for actionID in existingItem.alternateActionOrder {
                guard let action = existingActionsByCommandID.first(where: { $0.value.id == actionID })?.value,
                      action.commandID != primaryCommandID,
                      !representedCommandIDs.contains(action.commandID) else { continue }
                alternateActionOrder.append(action.id)
                disabledAlternateActionIDs.append(action.id)
                retainedActions.append(action)
                representedCommandIDs.insert(action.commandID)
            }
        }

        let item = try MenuItemConfiguration(
            primaryActionID: newActions[0].id,
            alternateActionIDs: enabledAlternateActionIDs,
            disabledAlternateActionIDs: disabledAlternateActionIDs,
            alternateActionOrder: alternateActionOrder,
            alias: existingItem.alias,
            icon: existingItem.icon,
            iconColor: existingItem.iconColor
        )
        var slots = configuration.menu.slots(for: app)
        slots[index] = .occupied(item)
        return try HostConfiguration(
            actions: configuration.actions.filter { !oldActionIDs.contains($0.id) }
                + newActions
                + retainedActions,
            menu: menu(applying: slots, to: configuration.menu, for: app)
        )
    }

    private func configuredEmptyMenuItem(
        at index: Int,
        pluginID: PluginID,
        primaryCommandID: CommandID,
        alternateCommandIDs: [CommandID],
        alternateCommandOrder: [CommandID],
        inputs: [CommandID: JSONValue],
        app: AppBundleIdentifier?
    ) throws -> HostConfiguration {
        let selectedAlternateIDs = Set(alternateCommandIDs)
        let orderedSelectedAlternateIDs = alternateCommandOrder.filter(selectedAlternateIDs.contains)
        let selectedCommandIDs = [primaryCommandID] + orderedSelectedAlternateIDs
        guard Set(selectedCommandIDs).count == selectedCommandIDs.count else {
            throw ConfigurationError.invalidMenu("A Command is selected more than once")
        }
        guard inputs.keys.allSatisfy(selectedCommandIDs.contains) else {
            throw ConfigurationError.invalidAction(
                "Configuration input references an unselected Command"
            )
        }
        let presetInputs = registry.menuItemPreset(for: pluginID)?.declaration.defaultInputs ?? [:]
        let newActions = try makeActions(
            selectedCommandIDs: selectedCommandIDs,
            pluginID: pluginID,
            inputs: inputs,
            fallbackInputs: presetInputs,
            existingActionsByCommandID: [:]
        )
        guard let primary = newActions.first else {
            throw ConfigurationError.invalidAction("A Primary Action is required")
        }
        let item = try MenuItemConfiguration(
            primaryActionID: primary.id,
            alternateActionIDs: newActions.dropFirst().map(\.id)
        )
        var slots = configuration.menu.slots(for: app)
        slots[index] = .occupied(item)
        return try HostConfiguration(
            actions: configuration.actions + newActions,
            menu: menu(applying: slots, to: configuration.menu, for: app)
        )
    }

    private func makeActions(
        selectedCommandIDs: [CommandID],
        pluginID: PluginID,
        inputs: [CommandID: JSONValue],
        fallbackInputs: [CommandID: JSONValue],
        existingActionsByCommandID: [CommandID: ActionConfiguration]
    ) throws -> [ActionConfiguration] {
        try selectedCommandIDs.map { commandID -> ActionConfiguration in
            guard let command = registry.command(for: pluginID, commandID: commandID) else {
                throw ConfigurationError.invalidAction("Command is unavailable")
            }
            let existingAction = existingActionsByCommandID[commandID]
            let input: JSONValue
            if !command.isConfigurable {
                input = .null
            } else {
                input = inputs[commandID]
                    ?? existingAction?.input
                    ?? fallbackInputs[commandID]
                    ?? .null
                if let problem = CommandInputValidation.problem(
                    with: input, for: command, in: registry.package(for: pluginID)?.manifest
                ) {
                    throw ConfigurationError.invalidAction(problem)
                }
            }
            return try makeAvailableAction(
                id: existingAction?.id ?? ActionID(UUID().uuidString),
                pluginID: pluginID,
                commandID: commandID,
                input: input
            )
        }
    }

    public func insertSlot(_ slot: MenuSlotConfiguration, at index: Int) throws {
        guard (0...configuration.menu.slots.count).contains(index) else {
            throw ConfigurationError.invalidMenu("Menu Slot index is out of range")
        }
        var slots = configuration.menu.slots
        slots.insert(slot, at: index)
        try replaceConfiguration(actions: configuration.actions, arrangedSlots: slots)
    }

    public func addingSlot(at index: Int) throws -> HostConfigurationEditor {
        let candidate = HostConfigurationEditor(registry: registry, configuration: configuration,
                                                resourceAvailability: resourceAvailability)
        try candidate.insertSlot(.empty, at: index)
        return candidate
    }

    public func removeSlot(at index: Int) throws {
        guard configuration.menu.slots.indices.contains(index) else {
            throw ConfigurationError.invalidMenu("Menu Item index is out of range")
        }
        guard configuration.menu.slots.count > 1 else {
            throw ConfigurationError.invalidMenu("A Menu must contain at least one Slot")
        }
        var slots = configuration.menu.slots
        slots.remove(at: index)
        try replaceConfiguration(actions: configuration.actions, arrangedSlots: slots)
    }

    @discardableResult
    public func placePreset(
        pluginID: PluginID,
        inSlotAt index: Int,
        replacing: Bool = false,
        for app: AppBundleIdentifier? = nil
    ) throws -> MenuItemConfiguration {
        guard configuration.menu.slots.indices.contains(index) else {
            throw ConfigurationError.invalidMenu("Menu Slot index is out of range")
        }
        return try editingMenuItem(at: index, for: app, keepsChanges: true) { _ in
            try placeEditablePreset(pluginID: pluginID, inSlotAt: index, replacing: replacing, app: app)
        }
    }

    private func placeEditablePreset(
        pluginID: PluginID,
        inSlotAt index: Int,
        replacing: Bool,
        app: AppBundleIdentifier?
    ) throws -> MenuItemConfiguration {
        let editedSlots = configuration.menu.slots(for: app)
        guard editedSlots[index].item == nil || replacing else {
            throw ConfigurationError.invalidMenu("Menu Slot is already occupied")
        }
        guard let preset = registry.menuItemPreset(for: pluginID), preset.isAvailable else {
            throw ConfigurationError.invalidAction("Preset is unavailable")
        }
        guard preset.readiness == .readyToUse else {
            throw ConfigurationError.invalidAction("Preset requires setup")
        }

        let declaration = preset.declaration
        let primaryCommandID = declaration.defaultPrimaryCommandID ?? preset.commands[0].id
        let commandIDs = [primaryCommandID] + declaration.defaultAlternateCommandIDs
        let newActions = try commandIDs.map { commandID -> ActionConfiguration in
            guard let command = preset.commands.first(where: { $0.id == commandID }) else {
                throw ConfigurationError.invalidAction("Preset defaults are incomplete")
            }
            let input: JSONValue
            if let configuredInput = declaration.defaultInputs[commandID] {
                input = configuredInput
            } else if !command.isConfigurable {
                input = .null
            } else {
                throw ConfigurationError.invalidAction("Preset defaults are incomplete")
            }
            return try ActionConfiguration(
                id: ActionID(UUID().uuidString),
                pluginID: pluginID,
                command: command,
                input: input
            )
        }
        let item = try MenuItemConfiguration(
            primaryActionID: newActions[0].id,
            alternateActionIDs: newActions.dropFirst().map(\.id)
        )
        let replacedActionIDs = Set(
            editedSlots[index].item.map {
                $0.boundActionIDs
            } ?? []
        )
        var slots = editedSlots
        slots[index] = .occupied(item)
        try replaceConfiguration(
            actions: configuration.actions.filter { !replacedActionIDs.contains($0.id) } + newActions,
            editedSlots: slots,
            for: app
        )
        return item
    }

    public func reorderSlots(order: [Int]) throws {
        let slots = configuration.menu.slots
        guard order.count == slots.count, Set(order) == Set(slots.indices) else {
            throw ConfigurationError.invalidMenu("Slot order must contain each existing Slot exactly once")
        }
        try replaceConfiguration(actions: configuration.actions, arrangedSlots: order.map { slots[$0] })
    }

    private func action(with id: ActionID) -> ActionConfiguration? {
        configuration.actions.first { $0.id == id }
    }

    private func makeAvailableAction(
        id: ActionID,
        pluginID: PluginID,
        commandID: CommandID,
        input: JSONValue
    ) throws -> ActionConfiguration {
        guard registry.isEnabled(for: pluginID) else {
            throw ConfigurationError.invalidAction("Plugin is unavailable")
        }
        guard let command = registry.command(for: pluginID, commandID: commandID) else {
            throw ConfigurationError.invalidAction("Command is unavailable")
        }
        return try ActionConfiguration(
            id: id,
            pluginID: pluginID,
            command: command,
            input: input
        )
    }

    private func replaceConfiguration(
        actions: [ActionConfiguration],
        editedSlots: [MenuSlotConfiguration],
        for app: AppBundleIdentifier?
    ) throws {
        let menu = try menu(applying: editedSlots, to: configuration.menu, for: app)
        configuration = try HostConfiguration(actions: actions, menu: menu)
    }

    private func replaceConfiguration(
        actions: [ActionConfiguration],
        arrangedSlots: [MenuSlotConfiguration]
    ) throws {
        let menu = try MenuConfiguration(slots: arrangedSlots)
        configuration = try HostConfiguration(actions: actions, menu: menu)
    }
}
