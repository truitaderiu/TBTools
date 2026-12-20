// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TBTools",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "TBTools", targets: ["TBTools"])
    ],
    targets: [
        .target(
            name: "CDFRBridge",
            path: "Sources/CDFRBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .executableTarget(
            name: "TBTools",
            dependencies: ["CDFRBridge"],
            path: "Sources/TBTools",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("Network"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("ApplicationServices")
            ]
        )
    ]
)
