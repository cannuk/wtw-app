// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "WTW",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "WTW",
            path: "Sources/WTW",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Network"),
                .linkedFramework("Carbon")
            ]
        )
    ]
)
