// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MmToolBox",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SMCKit", targets: ["SMCKit"]),
        .executable(name: "mm-smc-helper", targets: ["mm-smc-helper"]),
        .executable(name: "MmToolBox", targets: ["MmToolBox"])
    ],
    targets: [
        .target(
            name: "CSMCKit",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .systemLibrary(
            name: "CArchive",
            path: "Sources/CArchive"
        ),
        .target(
            name: "SMCKit",
            dependencies: ["CSMCKit"],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .executableTarget(
            name: "mm-smc-helper",
            dependencies: ["SMCKit"]
        ),
        .executableTarget(
            name: "MmToolBox",
            dependencies: ["SMCKit", "CSMCKit", "CArchive"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("Quartz")
            ]
        )
    ]
)
