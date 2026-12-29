// swift-tools-version: 5.9

import Foundation
import PackageDescription

// Source builds use the unpacked framework. SwiftPM extracts the ZIP for pub consumers.
let bridge = "Frameworks/MapLibreBridge.xcframework"
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let hasLocalBuild = FileManager.default.fileExists(atPath: root.appendingPathComponent(bridge).path)

let package = Package(
    name: "maplibre_flutter_gpu",
    platforms: [
        .iOS("15.5"),
        .macOS("14.3")
    ],
    products: [
        .library(
            name: "maplibre-flutter-gpu",
            targets: ["maplibre_flutter_gpu"]
        )
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .binaryTarget(
            name: "MapLibreBridge",
            path: hasLocalBuild ? bridge : bridge + ".zip"
        ),
        .target(
            name: "maplibre_flutter_gpu",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                "MapLibreBridge"
            ]
        )
    ]
)
