// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DayCue",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "DayCue",
            path: "Sources/DayCue",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("EventKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Security")
            ]
        )
    ]
)
