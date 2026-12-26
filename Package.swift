// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Spinnet",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SpinnetCore", targets: ["SpinnetCore"]),
        .library(name: "SpinnetPluginTestKit", targets: ["SpinnetPluginTestKit"]),
        .executable(name: "SpinnetHost", targets: ["SpinnetHost"]),
        .executable(name: "SpinnetAppScriptRunner", targets: ["SpinnetAppScriptRunner"]),
        .executable(name: "SpinnetPluginHelper", targets: ["SpinnetPluginHelper"]),
        .executable(name: "SpinnetToolTaskRunner", targets: ["SpinnetToolTaskRunner"]),
        .executable(name: "SpinnetHomebrewAskpass", targets: ["SpinnetHomebrewAskpass"]),
        .executable(name: "SpinnetBackgroundRemover", targets: ["SpinnetBackgroundRemover"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")
    ],
    targets: [
        .target(name: "SpinnetCore"),
        .executableTarget(name: "SpinnetAppScriptRunner", dependencies: ["SpinnetCore"], linkerSettings: [.linkedLibrary("sandbox")]),
        .target(name: "SpinnetWindowing"),
        // Native Reviewed Tool execution is unavailable to the Plugin helper
        // and public recorded TestKit; only the Host and fixed workers link it.
        .target(name: "SpinnetReviewedTools", dependencies: ["SpinnetCore"]),
        .executableTarget(name: "SpinnetToolTaskRunner", dependencies: ["SpinnetReviewedTools", "SpinnetCore"], linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "SpinnetHomebrewAskpass", dependencies: ["SpinnetReviewedTools", "SpinnetCore", "SpinnetWindowing"]),
        // Removes the root component that 1.0.0-beta.6.1 and earlier installed.
        // It depends on nothing, so that it stays small: the app carries it
        // once for each file of that component.
        .executableTarget(name: "SpinnetBackgroundRemover"),
        .executableTarget(name: "SpinnetTaskLogFixture", dependencies: ["SpinnetReviewedTools"], path: "Tests/Fixtures/Executables/SpinnetTaskLogFixture"),
        .executableTarget(
            name: "SpinnetHost",
            dependencies: ["SpinnetCore", "SpinnetReviewedTools", "SpinnetWindowing",
                           .product(name: "Sparkle", package: "Sparkle")],
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedFramework("AppKit", .when(platforms: [.macOS]))
            ]
        ),
        // The published contract (ADR 0013). Only the SDKs' sources are
        // built and embedded so the helper never
        // reads a file at run time.
        .target(
            name: "SpinnetPluginAPI",
            path: "PluginAPI/sdk",
            exclude: ["adaptive-layout.d.ts", "external-app-connections.d.ts", "homebrew-autoremove.d.ts",
                      "homebrew-management.d.ts", "spinnet.d.ts", "views.d.ts",
                      "update-source.d.ts", "plugin-icon.d.ts", "plugin-tags.d.ts"],
            sources: ["SpinnetSDK.swift"],
            resources: [.embedInCode("view-builders.js"), .embedInCode("spinnet.js"),
                        .embedInCode("adaptive-layout.js"), .embedInCode("autoremove.js"),
                        .embedInCode("command-output.js")]
        ),
        .executableTarget(
            name: "SpinnetPluginHelper",
            dependencies: ["SpinnetCore", "SpinnetPluginAPI"],
            linkerSettings: [
                .linkedFramework("JavaScriptCore", .when(platforms: [.macOS]))
            ]
        ),
        .executableTarget(
            name: "SpinnetViewSessionMeasurement",
            dependencies: ["SpinnetCore"],
            path: "Tools/ViewSessionMeasurement"
        ),
        .executableTarget(
            name: "SpinnetActivationSigner",
            dependencies: ["SpinnetCore"],
            path: "Tools/ActivationSigner"
        ),
        // Runs a Plugin's scripts in the real helper against recorded Host
        // Service answers. It must not depend on SpinnetHost, so a Plugin can
        // use it from its own repository (ADR 0014).
        .target(
            name: "SpinnetPluginTestKit",
            dependencies: ["SpinnetCore"],
            exclude: ["README.md"]
        ),
        .target(name: "SpinnetTestSupport", dependencies: ["SpinnetCore", "SpinnetKeyboardGuard"], path: "Tests/Support"),
        .target(name: "SpinnetKeyboardGuard", path: "Tests/KeyboardGuard"),
        .testTarget(
            name: "SpinnetPluginTestKitTests",
            dependencies: ["SpinnetPluginTestKit", "SpinnetCore", "SpinnetPluginHelper", "SpinnetTestSupport"]
        ),
        .testTarget(
            name: "SpinnetCoreTests",
            dependencies: ["SpinnetReviewedTools", "SpinnetTestSupport", "SpinnetCore", "SpinnetAppScriptRunner", "SpinnetPluginHelper", "SpinnetPluginTestKit", "SpinnetTaskLogFixture"]
        ),
        .testTarget(
            name: "SpinnetHostTests",
            dependencies: ["SpinnetReviewedTools", "SpinnetHost", "SpinnetPluginTestKit", "SpinnetTestSupport", "SpinnetKeyboardGuard", "SpinnetWindowing"]
        )
    ]
)
