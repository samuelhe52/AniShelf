// swift-tools-version: 6.2
//
//  Package.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/11/20.
//

import PackageDescription

let package = Package(
    name: "ScreenSaverKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ScreenSaverKit", targets: ["ScreenSaverKit"])
    ],
    dependencies: [.package(url: "https://github.com/samuelhe52/SubjectFrame.git", exact: "0.3.0")],
    targets: [
        .target(name: "ScreenSaverKit", dependencies: [.product(name: "SubjectFrame", package: "SubjectFrame")]),
        // Plays layouts over the local snapshot for design review: `make run-saver-demo`.
        .executableTarget(
            name: "ScreenSaverDemo",
            dependencies: [
                "ScreenSaverKit", .product(name: "SubjectFrame", package: "SubjectFrame"),
                .product(name: "SubjectFrameVision", package: "SubjectFrame")
            ]),
        .testTarget(
            name: "ScreenSaverKitTests",
            dependencies: ["ScreenSaverKit", .product(name: "SubjectFrame", package: "SubjectFrame")])
    ]
)
