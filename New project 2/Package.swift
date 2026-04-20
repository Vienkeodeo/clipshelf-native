// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "ClipShelfNative",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "ClipShelfNative",
            targets: ["ClipShelfNative"]
        )
    ],
    targets: [
        .executableTarget(
            name: "ClipShelfNative",
            path: "Sources/ClipShelfNative"
        )
    ]
)
