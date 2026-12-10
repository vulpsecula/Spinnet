import AppKit
import SpinnetCore

func disclosureCapabilities(manifest: PluginManifest, commands: [CommandDeclaration], commandIDs: Set<CommandID>?,
                            inputs: [CommandID: JSONValue]) -> [PluginCapability] {
    manifest.capabilities.filter { capability in
        commandIDs == nil || commands.contains {
            manifest.requiredCapabilities(for: $0, input: inputs[$0.id]).contains(capability)
                || manifest.optionalCapabilities(forCommand: $0).contains(capability)
        }
    }
}
