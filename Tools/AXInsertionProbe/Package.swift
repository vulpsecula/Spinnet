// swift-tools-version: 5.9

import Foundation
import PackageDescription

// script/ax_insertion_matrix.sh stages one Host per package. The frozen
// Host A2 uses its own SpinnetCore and predates SpinnetWindowing.
let current = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Sources/AXInsertionProbe/HostCurrent")
let usesCurrentHost = FileManager.default.fileExists(atPath: current.path)
var hostModules: [Target] = [.target(name: "SpinnetCore")]
if usesCurrentHost { hostModules.append(.target(name: "SpinnetWindowing")) }

let package = Package(
    name: "AXInsertionProbe",
    platforms: [
        .macOS(.v13)
    ],
    targets: hostModules + [
        .executableTarget(
            name: "AXInsertionProbe",
            dependencies: hostModules.map { .target(name: $0.name) },
            swiftSettings: usesCurrentHost ? [.define("HOST_CURRENT")] : [],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon")
            ]
        ),
        .executableTarget(
            name: "AXProbeFixture",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        )
    ]
)
