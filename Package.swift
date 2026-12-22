// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "VirtualDisplayStudio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "VirtualDisplayCore", targets: ["VirtualDisplayCore"]),
        .executable(name: "VirtualDisplayStudio", targets: ["VirtualDisplayStudio"]),
        .executable(name: "vdctl", targets: ["vdctl"]),
    ],
    targets: [
        .target(
            name: "CPrivateAPI",
            path: "Sources/CPrivateAPI",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-fobjc-arc"])
            ],
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Foundation"),
                .linkedFramework("ColorSync"),
                .linkedFramework("IOKit")
            ]
        ),
        .target(
            name: "VirtualDisplayCore",
            dependencies: ["CPrivateAPI"],
            path: "Sources/VirtualDisplayCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ColorSync"),
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "VirtualDisplayStudio",
            dependencies: ["VirtualDisplayCore", "CPrivateAPI"],
            path: "Sources/VirtualDisplayStudio",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ColorSync")
            ]
        ),
        .executableTarget(
            name: "vdctl",
            dependencies: ["VirtualDisplayCore"],
            path: "Sources/vdctl"
        ),
    ]
)
