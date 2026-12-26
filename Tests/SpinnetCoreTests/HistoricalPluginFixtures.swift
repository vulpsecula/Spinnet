import SpinnetTestSupport
import Foundation
import SpinnetCore
import SpinnetPluginTestKit

enum WindowPositionFixture {
    static func load() throws -> PluginPackage {
        try legacyPlugin("WindowPosition")
    }
}

enum TranslatorFixture {
    static func load() throws -> PluginPackage {
        try legacyPlugin("Translator")
    }
}

private func legacyPlugin(_ name: String) throws -> PluginPackage {
    let directory = TestRepository.tests.appendingPathComponent("Fixtures/HostPlugins")
    return try PluginUnderTest(packageAt: directory.appendingPathComponent(name + ".spinnetplugin")).package
}
