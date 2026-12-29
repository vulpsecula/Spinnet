import SpinnetTestSupport
import XCTest
@testable import SpinnetCore

final class ZipArchiveTests: XCTestCase {
    private var directory: URL!
    private let limits = ZipArchive.Limits(entries: 100, unpackedBytes: 8 * 1024 * 1024)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    private func archive(_ contents: [String: Data]) throws -> URL {
        let url = directory.appendingPathComponent("made.zip")
        try ZipArchive.write(contents.sorted { $0.key < $1.key }.map { .init(path: $0.key, content: .data($0.value)) },
                             to: url, limits: limits)
        return url
    }

    func testWhatIsWrittenComesBackAndOtherToolsReadIt() throws {
        var random = SystemRandomNumberGenerator()
        let contents: [String: Data] = [
            "empty": Data(), "one": Data([7]), "folder/deep/text.json": Data(String(repeating: "Spinnet ", count: 200_000).utf8),
            "noise": Data((0..<300_000).map { _ in UInt8.random(in: 0...255, using: &random) }), "名字.txt": Data("你好".utf8)
        ]
        let url = try archive(contents)
        XCTAssertLessThan(try Data(contentsOf: url).count, 400_000, "Text is compressed")

        let out = directory.appendingPathComponent("out")
        let paths = try ZipArchive.unpack(Data(contentsOf: url), into: out, limits: limits)
        XCTAssertEqual(Set(paths.map { $0.joined(separator: "/") }), Set(contents.keys))
        for (path, data) in contents { XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent(path)), data, path) }

        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        let other = directory.appendingPathComponent("ditto")
        ditto.arguments = ["-x", "-k", url.path, other.path]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)
        for (path, data) in contents { XCTAssertEqual(try Data(contentsOf: other.appendingPathComponent(path)), data, path) }
    }

    func testTheWriterRefusesWhatTheReaderWould() throws {
        let url = directory.appendingPathComponent("refused.zip")
        func write(_ sources: [ZipArchive.Source], _ limits: ZipArchive.Limits) throws {
            try ZipArchive.write(sources, to: url, limits: limits)
        }
        XCTAssertThrowsError(try write([.init(path: "../up", content: .data(Data()))], limits)) {
            XCTAssertEqual($0 as? ZipArchive.Refusal, .unsafePath("../up"))
        }
        XCTAssertThrowsError(try write([.init(path: "a", content: .data(Data(count: 11)))], .init(entries: 1, unpackedBytes: 10))) {
            XCTAssertEqual($0 as? ZipArchive.Refusal, .tooLarge)
        }
        XCTAssertThrowsError(try write([.init(path: "a", content: .data(Data())), .init(path: "b", content: .data(Data()))],
                                       .init(entries: 1, unpackedBytes: 10))) {
            XCTAssertEqual($0 as? ZipArchive.Refusal, .tooManyEntries)
        }
    }

    func testADamagedOrCutArchiveIsRefused() throws {
        let data = try Data(contentsOf: archive(["a": Data(repeating: 1, count: 5000), "b": Data((0..<200).map { UInt8($0) })]))
        for length in stride(from: 0, to: data.count, by: 7) {
            XCTAssertThrowsError(try ZipArchive.unpack(data.prefix(length), into: directory.appendingPathComponent("cut-\(length)"), limits: limits))
        }
        var damaged = data
        let byte = try XCTUnwrap(damaged.range(of: Data((0..<200).map { UInt8($0) }))).lowerBound + 50
        damaged[byte] ^= 0xFF
        XCTAssertThrowsError(try ZipArchive.unpack(damaged, into: directory.appendingPathComponent("damaged"), limits: limits)) {
            XCTAssertEqual($0 as? ZipArchive.Refusal, .damaged("b", .checksum))
        }
    }
}
