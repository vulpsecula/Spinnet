import SpinnetCore
import Foundation

/// Converts frozen native CLI package targets into Host-owned review rows.
/// Every target shares one aggregate bound.
enum HomebrewTaskNativeConfirmation {
    /// The same frozen inputs drive execution, summary and paged target rows.
    /// Batch steps take precedence; a selected batch uses resolvedInput.names.
    static func selectedPackages(_ input: HomebrewTaskInput, _ evaluation: HomebrewTaskEvaluation) throws -> [(kind: String, name: String)] {
        if input.operation == "autoremove", case .array(let packages)? = evaluation.package.value(atPointer: "/packages") {
            return try packages.map { record in
                guard record.value(atPointer: "/kind") == .string("formula"), case .string(let name)? = record.value(atPointer: "/name"), HomebrewTaskInput.validPackageName(name) else { throw PluginHostServiceError.tool(.planChanged) }
                return ("formula", name)
            }
        }
        var targets: [(kind: String, name: String)] = []
        for input in evaluation.steps.isEmpty ? [evaluation.resolvedInput] : evaluation.steps {
            guard ["formula", "cask"].contains(input.kind) else { continue }
            if case .array(let names)? = input.fields["names"] {
                for name in names {
                    guard case .string(let value) = name, HomebrewTaskInput.validPackageName(value) else { throw PluginHostServiceError.tool(.planChanged) }
                    targets.append((input.kind, value))
                }
            } else if HomebrewTaskInput.validPackageName(input.name) { targets.append((input.kind, input.name)) }
        }
        return targets
    }

    /// What the user is asked, from the evaluation the Task is held to.
    static func confirmation(of input: HomebrewTaskInput, _ evaluation: HomebrewTaskEvaluation,
                             cancellation: HostFetchedSections.Cancellation) throws -> HostConfirmation {
        let package = evaluation.package, resolved = evaluation.resolvedInput, steps = evaluation.steps
        // The Host shows these words in the interface language; names,
        // versions and sources stay as Homebrew reports them.
        let from = HostReviewedToolTasks.text(package, "installed_version"), to = HostReviewedToolTasks.text(package, "version"), tap = HostReviewedToolTasks.text(package, "tap")
        let action = HostText(key: input.displayOperation.lowercased(), arguments: [])
        var disclosure = [resolved.name.isEmpty ? HostText("Homebrew will %@.", action)
            : HostText("Homebrew will %@ %@.", action, .verbatim(resolved.name))]
        if ["link", "unlink"].contains(input.operation) {
            if !from.isEmpty { disclosure.append(HostText("Installed version: %@.", .verbatim(from))) }
        } else if !from.isEmpty || !to.isEmpty {
            disclosure.append(HostText("Version: %@ → %@.", from.isEmpty ? HostText("not installed") : .verbatim(from),
                                       to.isEmpty ? HostText("current") : .verbatim(to)))
        }
        if !tap.isEmpty { disclosure.append(HostText("Source: %@.", .verbatim(tap))) }
        if ["update", "refreshCatalog"].contains(input.operation) { disclosure = [HostText("Homebrew will update itself, all taps, and formula and cask definitions. This updates all of Homebrew, even when started from one package. Later package actions use the updated definitions and recheck tap sources. Stopping does not undo changes already made.")] }
        if ["trust", "tap"].contains(input.operation) { disclosure.append(HostText("This enables third-party code to run with your account's rights. Trust is your explicit choice.")) }
        if input.operation == "untap" || input.operation == "untrust" { disclosure.append(HostText("Existing packages may become unavailable to Homebrew.")) }
        if case .string(let language)? = input.fields["language"] { disclosure.append(HostText("Reinstalls the App with language %@.", .verbatim(language))) }
        if input.fields["zap"] == .bool(true) { disclosure.append(HostText("Zap deletes related settings and files and may delete files shared by Apps.")) }
        if input.operation == "autoremove", case .array(let packages)? = package.value(atPointer: "/packages") {
            let names = packages.compactMap { item -> String? in if case .string(let name)? = item.value(atPointer: "/name") { return name }; return nil }
            disclosure = [HostText("Homebrew will uninstall formulae installed only as dependencies that are no longer needed."),
                          names.count <= 100 ? HostText("Chosen formulae: %@.", .verbatim(names.joined(separator: ", ")))
                              : HostText("Every chosen formula is listed in the complete review below."),
                          HostText("Cask Apps and packages installed on request are retained. This differs from cleaning old versions and cached downloads.")]
        }
        if input.operation == "cleanup" { disclosure.append(input.fields["pruneAll"] == .bool(true) ? HostText("All cached Homebrew downloads and old package versions may be deleted.") : HostText("Cached Homebrew files older than the selected age and old package versions may be deleted.")) }
        if input.operation.hasPrefix("service") { disclosure.append(HostText("Changes the selected service for your account, including launch at login. It may continue running after Spinnet exits.")) }
        let reviewedPackages: [JSONValue] = { if case .array(let values)? = package.value(atPointer: "/packages") { return values }; return [package] }()
        if case .string(let summary)? = package.value(atPointer: "/repair_summary") { disclosure.append(.verbatim(summary)) }
        disclosure.append(HostText("Homebrew runs with your account and manages its own installers and scripts. Cask changes first try system Touch ID when available and configured for sudo. If sudo still needs your login password, Spinnet will ask for it in a separate password window. It is passed to sudo and is never shared with the Plugin or saved by Spinnet."))
        if ["upgrade", "upgradeAll", "upgradeSelected", "uninstall", "changeLanguage"].contains(input.operation), reviewedPackages.contains(where: { $0.value(atPointer: "/quits_app") == .bool(true) }) { disclosure.append(HostText("Homebrew may quit the affected App first.")) }
        disclosure.append(HostText("Dependencies and dependents may also change. Stopping does not undo changes. This Task prevents idle system sleep until it ends."))
        let isUpgrade = ["upgrade", "upgradeAll", "upgradeSelected"].contains(input.operation)
        if !steps.isEmpty || input.operation == "upgradeSelected", input.operation != "doctorFix" {
            let targets = try selectedPackages(input, evaluation).map(\.name)
            disclosure.insert(HostText("Chosen packages: %@.", targets.count <= 100 ? .verbatim(targets.joined(separator: ", "))
                : HostText("Every selected package is listed in the complete review below.")), at: 0)
        }
        let details = !steps.isEmpty || ["upgradeSelected", "autoremove"].contains(input.operation)
            ? try details(input, evaluation, cancellation: cancellation) : nil
        if let details, isUpgrade {
            let targets = details.actionRows.compactMap(\.packageName)
            return HostConfirmation(title: targets.count == 1 ? HostText("Upgrade %@?", .verbatim(targets[0]))
                                        : HostText("Upgrade %@ packages?", .verbatim(String(targets.count))),
                message: disclosure, confirmTitle: HostText("Upgrade"), isDestructive: true, details: details, usesRefusedFill: false)
        }
        let confirmation = HostConfirmation(title: HostText("Confirm Homebrew: %@", HostText(key: input.displayOperation, arguments: [])),
            message: disclosure, confirmTitle: HostText("Continue"), isDestructive: true,
            usesRefusedFill: ["uninstall", "autoremove", "cleanup"].contains(input.operation))
        return details.map(confirmation.with(details:)) ?? confirmation
    }

    static func details(_ input: HomebrewTaskInput, _ evaluation: HomebrewTaskEvaluation,
                        cancellation: HostFetchedSections.Cancellation) throws -> HostConfirmationDetails {
        if input.operation == "autoremove" {
            let targets = try selectedPackages(input, evaluation)
            let rows = targets.map { target in
                HostConfirmationDetails.Row(id: "autoremove/" + target.name, title: HostText("Remove %@", .verbatim(target.name)),
                    detail: [HostText("Installed formula dependency that Homebrew considers unused. No cask App is removed.")])
            }
            return try HostConfirmationDetails(title: HostText("Remove Unused Dependencies"),
                summary: [HostText("%@ installed formula dependencies will be uninstalled. Every candidate is listed below. Stopping does not undo removals.", .verbatim(String(targets.count)))], rows: rows)
        }
        var rows: [HostConfirmationDetails.Row] = []
        var totalBytes = 0
        func add(_ id: String, _ title: HostText, _ detail: [HostText], presentation: HostConfirmationDetails.Row.Presentation = .action,
                 packageName: String? = nil, versions: HostText? = nil) throws {
            guard !cancellation.isCancelled else { throw PluginHostServiceError.unavailable("The Task preparation was cancelled") }
            let row = HostConfirmationDetails.Row(id: id, title: title, detail: detail, presentation: presentation,
                                                  packageName: packageName, packageVersions: versions)
            let size = id.utf8.count + row.title.utf8.count + row.detail.utf8.count
            guard rows.count < HostConfirmationDetails.maximumRows, size <= HostConfirmationDetails.maximumBytes - totalBytes else {
                throw PluginHostServiceError.tool(.outputTooLarge)
            }
            totalBytes += size
            rows.append(row)
        }
        let metadata: [JSONValue] = { if case .array(let values)? = evaluation.package.value(atPointer: "/packages") { return values }; return [evaluation.package] }()
        let selectedPackages = try selectedPackages(input, evaluation)
        let operation = ["upgrade", "upgradeAll", "upgradeSelected"].contains(input.operation) ? "Upgrade" : input.displayOperation
        // The Host shows these words in the interface language; versions,
        // sources, dependencies and warnings stay as Homebrew reports them.
        for target in selectedPackages {
            let record = metadata.first { $0.value(atPointer: "/name") == .string(target.name) && $0.value(atPointer: "/kind") == .string(target.kind) }
            func value(_ field: String) -> String? { if case .string(let text)? = record?.value(atPointer: "/" + field) { return text }; return nil }
            let from = value("installed_version").map(HostText.verbatim) ?? HostText("not installed")
            let to = value("version").map(HostText.verbatim) ?? HostText("unknown")
            var description = [HostText("%@ → %@ (%@)", from, to, .verbatim(target.kind)),
                               HostText("Source: %@", value("tap").map(HostText.verbatim) ?? HostText("unknown"))]
            if case .array(let dependencies)? = record?.value(atPointer: "/dependencies"), !dependencies.isEmpty {
                description.append(HostText("Declared dependencies: %@", .verbatim(dependencies.compactMap { if case .string(let text) = $0 { return text }; return nil }.joined(separator: ", "))))
            }
            if case .array(let warnings)? = record?.value(atPointer: "/warnings"), !warnings.isEmpty {
                description.append(HostText("Warnings:"))
                description.append(.verbatim(warnings.compactMap { if case .string(let text) = $0 { return text }; return nil }.joined(separator: "\n")))
            }
            try add("package-target/" + target.kind + "/" + target.name,
                    HostText("%@ %@", HostText(key: operation, arguments: []), .verbatim(target.name)), description,
                    packageName: target.name, versions: HostText("%@ → %@", from, to))
        }
        if case .array(let paths)? = evaluation.package.value(atPointer: "/repair_directories") {
            for (index, path) in paths.enumerated() {
                guard case .string(let text) = path else { throw PluginHostServiceError.tool(.planChanged) }
                try add("repair/\(index)", HostText("Restore Homebrew folder ownership"),
                        [.verbatim(text), HostText("Restore ownership of root-owned items in this Homebrew folder to your account. Permissions are not changed.")])
            }
        }
        return try HostConfirmationDetails(title: HostText("Packages and Changes"), summary: [HostText("Review the selected packages and any additional changes below.")], rows: rows)
    }
}
