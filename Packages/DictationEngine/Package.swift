// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import PackageDescription

let package = Package(
    name: "DictationEngine",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DictationEngine", type: .dynamic, targets: ["DictationEngine"]),
        .executable(name: "DictationHelper", targets: ["DictationHelper"]),
    ],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift.git", from: "0.9.0"),
    ],
    targets: [
        .target(
            name: "DictationEngine",
            dependencies: [
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
            ],
            path: "Sources/DictationEngine"
        ),
        .executableTarget(
            name: "DictationHelper",
            dependencies: ["DictationEngine"],
            path: "Sources/DictationHelper"
        ),
    ]
)
