import Foundation
import SpinnetPluginTestKit
import SpinnetTestSupport
import XCTest
@testable import SpinnetCore

final class PluginLocalizationTests: XCTestCase {
    private var fixture: URL {
        TestRepository.root.appendingPathComponent("Tests/Fixtures/Localization.spinnetplugin")
    }

    private func package() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.copyItem(at: fixture, to: root)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.removeItem(at: root.appendingPathComponent("localizations"))
        return root
    }

    private func directory(in root: URL) throws -> URL {
        let directory = root.appendingPathComponent("localizations")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func write(_ value: JSONValue, to file: URL) throws {
        try JSONEncoder().encode(value).write(to: file)
    }

    private func assertRefused(_ root: URL, contains reason: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        // All tables are checked even when the Host runs in English.
        XCTAssertThrowsError(try PluginManifestLoader.load(packageAt: root, languages: ["en"]), file: file, line: line) { error in
            guard case ConfigurationError.invalidManifest(let message) = error else {
                return XCTFail("Expected a manifest refusal: \(error)", file: file, line: line)
            }
            XCTAssertTrue(message.contains(reason), message, file: file, line: line)
        }
    }

    func testLanguageMatchingUsesThePreferenceOrderAndEnglishFallback() {
        let tags = ["zh-Hans", "en-GB"]
        for (preferences, language) in [
            (["en"], "en"), (["zh-Hans-CN"], "zh-Hans"), (["zh-Hans"], "zh-Hans"),
            (["ja"], "en"), (["en-GB"], "en-GB"), (["ja", "zh-Hans"], "zh-Hans")
        ] {
            XCTAssertEqual(PluginLanguage.best(among: tags, for: preferences), language)
        }
        XCTAssertEqual(PluginLanguage.best(among: [], for: ["zh-Hans"]), "en")
    }

    func testPackageWithoutLocalizationsAndMissingEntriesUseEnglish() throws {
        let plain = try PluginManifestLoader.load(packageAt: package(), languages: ["zh-Hans"])
        XCTAssertEqual(plain.language, "en")
        XCTAssertEqual(plain.strings, [:])
        XCTAssertEqual(plain.manifest.name, "Greeting")
        let localized = try PluginManifestLoader.load(packageAt: fixture, languages: ["zh-Hans-CN"])
        XCTAssertEqual(localized.language, "zh-Hans")
        XCTAssertEqual(localized.manifest.name, "问候")
        XCTAssertEqual(localized.manifest.commands[0].title, "打招呼")
        XCTAssertEqual(localized.manifest.commands[0].explanation, "Greets someone.")
        XCTAssertEqual(localized.strings["Say hello"], "打招呼")
    }

    func testManifestTranslatesOnlyDeclaredDisplayText() throws {
        let source = try JSONDecoder().decode(PluginManifest.self, from: Data("""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "Greeting", "name": "Greeting", "description": "Greets you.", "version": "1.0.0", "tags":["text"],
          "commands": [
            {"id":"Hello", "title":"Hello", "description":"Description", "execution":"javascript", "script":"run.js",
             "configuration_field":{"kind":"choice","title":"Field","placeholder":"Hint","choices":["Value"],"choice_titles":["Choice"]}},
            {"id":"Other", "title":"Other", "execution":"javascript", "script":"run.js",
             "configuration_fields":[
                {"kind":"choice","key":"Value","title":"Field","placeholder":"Hint","choices":["Value"],"choice_titles":["Choice"]},
                {"kind":"choice","key":"Raw","choices":["Value"]},
                {"kind":"text","key":"dependent","used_when":{"key":"Raw","values":["Value"]}}
             ]}
          ],
          "settings_fields":[
            {"kind":"choice","key":"setting","title":"Field","placeholder":"Hint","group":"Group","choices":["Value"],"choice_titles":["Choice"],"overridable":true},
            {"kind":"list","key":"rows","title":"Field","group":"Group","max_rows":2,
             "columns":[{"key":"Value","kind":"text","title":"Column","placeholder":"Hint","unique":true,"max_length":10}]}
          ],
          "default_settings":{"setting":"Value","rows":[{"Value":"Value"}]}
        }
        """.utf8))
        let strings = ["Greeting":"问候", "Greets you.":"向你问好。", "Hello":"你好", "Description":"描述", "Field":"字段", "Hint":"提示",
                       "Choice":"选项", "Group":"分组", "Column":"列", "Value":"值", "text":"文字",
                       "run.js":"脚本", "1.0.0":"版本", "setting":"设置"]
        let translated = try source.localized(by: strings)
        XCTAssertEqual(translated.id, source.id)
        XCTAssertEqual(translated.name, "问候")
        XCTAssertEqual(source.explanation, "Greets you.")
        XCTAssertEqual(translated.explanation, "向你问好。")
        XCTAssertEqual(translated.version, source.version)
        XCTAssertEqual(translated.tags, source.tags)
        XCTAssertEqual(translated.preset, source.preset)
        XCTAssertEqual(translated.defaultSettings, source.defaultSettings)
        XCTAssertEqual(translated.externalAppConnections, source.externalAppConnections)
        XCTAssertEqual(translated.commands[0].title, "你好")
        XCTAssertEqual(translated.commands[0].explanation, "描述")
        XCTAssertTrue(translated.commands[0].matchesExecutableDefinition(source.commands[0]))
        let single = try XCTUnwrap(translated.commands[0].configurationField)
        let multiple = translated.commands[1].configurationFields
        let setting = translated.settingsFields[0]
        for field in [single, multiple[0], setting] {
            XCTAssertEqual(field.title, "字段")
            XCTAssertEqual(field.placeholder, "提示")
            XCTAssertEqual(field.choices, ["Value"])
            XCTAssertEqual(field.choiceTitles, ["选项"])
        }
        XCTAssertEqual(multiple[0].key, "Value")
        XCTAssertEqual(multiple[1...2], source.commands[1].configurationFields[1...2])
        XCTAssertEqual(setting.key, "setting")
        XCTAssertEqual(setting.group, "分组")
        XCTAssertTrue(setting.overridable)
        let list = translated.settingsFields[1]
        XCTAssertEqual(list.title, "字段")
        XCTAssertEqual(list.group, "分组")
        XCTAssertEqual(list.maxRows, 2)
        XCTAssertEqual(list.columns, [.init(key: "Value", kind: .text, title: "列",
                                           placeholder: "提示", unique: true, maxLength: 10)])
    }

    func testExternalAppNamesTemplatesAndPresetInputsRemainVerbatim() throws {
        let root = TestRepository.tests.appendingPathComponent("Fixtures/HostPlugins/Shottr.spinnetplugin")
        let manifest = try PluginManifestLoader.load(packageAt: root, languages: ["en"]).manifest
        let translated = try manifest.localized(by: ["Shottr": "截屏", "area": "区域", "delay_seconds": "延迟",
                                                     "3": "三", "shottr.capture_area": "捕获", "apps.openDeepLink": "打开"])
        XCTAssertEqual(translated.name, "截屏")
        XCTAssertEqual(translated.capabilityScopes, manifest.capabilityScopes)
        XCTAssertEqual(translated.preset, manifest.preset)
        XCTAssertEqual(translated.commands, manifest.commands)
    }

    func testRejectsInvalidDirectoryAndFiles() throws {
        let root = try package()
        let path = root.appendingPathComponent("localizations")
        try Data().write(to: path)
        assertRefused(root, contains: "localizations")
        try FileManager.default.removeItem(at: path)
        try FileManager.default.createSymbolicLink(at: path, withDestinationURL: fixture.appendingPathComponent("localizations"))
        assertRefused(root, contains: "localizations")
        try FileManager.default.removeItem(at: path)
        try FileManager.default.createSymbolicLink(at: path, withDestinationURL: root.appendingPathComponent("missing"))
        assertRefused(root, contains: "localizations")
        try FileManager.default.removeItem(at: path)
        let dir = try directory(in: root)
        try Data().write(to: dir.appendingPathComponent(".DS_Store"))
        for name in ["en.json", "en-Latn.json", "EN-GB.json", "zh_hans.json", "zh-hans.json", "de.txt", "invalid-tag.json"] {
            let url = dir.appendingPathComponent(name)
            try Data("{}".utf8).write(to: url)
            assertRefused(root, contains: name)
            try FileManager.default.removeItem(at: url)
        }
        let file = dir.appendingPathComponent("zh-Hans.json")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        assertRefused(root, contains: file.lastPathComponent)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: fixture.appendingPathComponent("localizations/zh-Hans.json"))
        assertRefused(root, contains: file.lastPathComponent)
        try FileManager.default.removeItem(at: file)
        try Data("{}".utf8).write(to: dir.appendingPathComponent("en-GB.json"))
        XCTAssertEqual(try PluginManifestLoader.load(packageAt: root, languages: ["en-GB"]).language, "en-GB")
        for index in 100...131 {
            try Data("{}".utf8).write(to: dir.appendingPathComponent("es-\(index).json"))
        }
        assertRefused(root, contains: "32 files")
    }

    func testTableSchemaAndLoaderAgreeOnShapeAndEntryLimits() throws {
        let root = try package()
        let file = try directory(in: root).appendingPathComponent("zh-Hans.json")
        let schema = try JSONSchemaSubsetValidator(schemaAt: TestRepository.root
            .appendingPathComponent("PluginAPI/schemas/localization.schema.json"))
        let long = String(repeating: "a", count: 4097)
        let cases: [(JSONValue, Bool)] = [
            (.object([:]), true), (.object(["Hi {x}": .string("{x} 好")]), true),
            (.object([String(repeating: "a", count: 4096): .string(String(repeating: "b", count: 4096))]), true),
            (.array([]), false), (.string("hello"), false),
            (.object(["": .string("value")]), false), (.object([" \n": .string("value")]), false),
            (.object(["key": .string("")]), false), (.object(["key": .string(" \t")]), false),
            (.object(["key": .string("\u{200B}")]), false),
            (.object([long: .string("value")]), false), (.object(["key": .string(long)]), false),
            (.object(["key": .number(1)]), false), (.object(["key": .null]), false),
            (.object(["key": .object([:])]), false), (.object(["key": .array([])]), false),
            (.object(Dictionary(uniqueKeysWithValues: (0..<2000).map { ("key\($0)", .string("value")) })), true),
            (.object(Dictionary(uniqueKeysWithValues: (0..<2001).map { ("key\($0)", .string("value")) })), false)
        ]
        for (value, valid) in cases {
            try write(value, to: file)
            XCTAssertEqual(schema.errors(for: value).isEmpty, valid)
            if valid {
                XCTAssertNoThrow(try PluginManifestLoader.load(packageAt: root, languages: ["en"]))
            } else { assertRefused(root, contains: "zh-Hans.json") }
        }
    }

    func testRejectsInvalidEncodingSizeTokensAndLocalizedManifest() throws {
        let root = try package()
        let file = try directory(in: root).appendingPathComponent("zh-Hans.json")
        for data in [Data([0xff]), Data("{".utf8), try XCTUnwrap("{}".data(using: .utf16LittleEndian)),
                     Data(repeating: 32, count: 256 * 1024 + 1)] {
            try data.write(to: file)
            assertRefused(root, contains: "zh-Hans.json")
        }
        try Data(("{}" + String(repeating: " ", count: 256 * 1024 - 2)).utf8).write(to: file)
        XCTAssertNoThrow(try PluginManifestLoader.load(packageAt: root))
        for value in ["missing", "{other}", "{x} {other}"] {
            try write(.object(["Hello {x}": .string(value)]), to: file)
            assertRefused(root, contains: "Hello {x}")
        }
        try write(.object(["Hello {x}\u{0301}": .string("missing")]), to: file)
        assertRefused(root, contains: "zh-Hans.json")
        try write(.object(["Hello {x}": .string("{x} {x}")]), to: file)
        XCTAssertNoThrow(try PluginManifestLoader.load(packageAt: root))
        try write(.object(["Greeting": .string(String(repeating: "a", count: 257))]), to: file)
        assertRefused(root, contains: "zh-Hans.json")
    }

    func testLocalizedSDKInTheRealHelperThroughTheTestKit() throws {
        let helper = try PluginTestHelper(environment: .init(hostVersion: "1.0.0", preferredLanguage: "ja", language: "ja"))
        defer { helper.shutdown() }
        let chinese = try PluginUnderTest(packageAt: fixture, language: "zh-Hans")
        let english = try PluginUnderTest(packageAt: fixture)
        XCTAssertEqual(chinese.manifest.commands[0].title, "打招呼")
        XCTAssertEqual(english.manifest.commands[0].title, "Say hello")
        let result = try helper.run(.init("greet"), of: chinese, answering: RecordedHostServices()).result.get()
        XCTAssertEqual(result, .object([
            "language": .string("zh-Hans"), "greeting": .string("你好，Ada！"),
            "once": .string("{x}，3，3"), "fallback": .string("Missing true {other}"),
            "prototype": .string("constructor"), "ownPrototype": .string("原型"),
            "inherited": .string("{constructor} {x}"), "literal": .string("Space {with space}, {}, {not-a-token}"),
            "invalid": .bool(true)
        ]))
        let fallback = try helper.run(.init("greet"), of: english, answering: RecordedHostServices()).result.get()
        XCTAssertEqual(fallback.value(atPointer: "/language"), .string("en"))
        XCTAssertEqual(fallback.value(atPointer: "/greeting"), .string("Hello, Ada!"))
        XCTAssertEqual(fallback.value(atPointer: "/ownPrototype"), .string("__proto__"))
    }
}
