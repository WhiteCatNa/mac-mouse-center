// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacMouseCenter",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "MacMouseCore", targets: ["MacMouseCore"]),
        .library(name: "MacMouseSystem", targets: ["MacMouseSystem"]),
        .executable(name: "mac-mouse-center", targets: ["mac-mouse-center"]),
        .executable(name: "MacMouseCenter", targets: ["MacMouseCenter"])
    ],
    targets: [
        .target(
            name: "MacMouseCore",
            path: "Sources/MacMouseCore"
        ),
        .target(
            name: "MacMouseSystem",
            dependencies: ["MacMouseCore"],
            path: "Sources/MacMouseSystem",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "mac-mouse-center",
            dependencies: ["MacMouseCore", "MacMouseSystem"],
            path: "Sources/mac-mouse-center"
        ),
        .executableTarget(
            name: "MacMouseCenter",
            dependencies: ["MacMouseCore", "MacMouseSystem"],
            path: "Sources/MacMouseCenter",
            exclude: ["Info.plist", "AppIcon.icns"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("UserNotifications")
            ]
        ),
        .testTarget(
            name: "MacMouseTests",
            dependencies: ["MacMouseCore", "MacMouseSystem"],
            path: "Tests/MacMouseTests"
        )
    ]
)
