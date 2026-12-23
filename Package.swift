// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TailRemoteViewer",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "TailRemoteViewer", targets: ["TailRemoteViewer"]),
        .library(name: "ViewerKit", targets: ["ViewerKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
    ],
    targets: [
        .target(name: "ViewerKit"),
        .executableTarget(
            name: "TailRemoteViewer",
            dependencies: ["ViewerKit", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "ViewerKitTests", dependencies: ["ViewerKit"]),
    ]
)
