// swift-tools-version: 5.10
import PackageDescription
import Foundation

// libwebp линкуется статически из Homebrew (`brew install webp`), чтобы .app не зависел от brew.
let webp = ProcessInfo.processInfo.environment["WEBP_PREFIX"] ?? "/opt/homebrew/opt/webp"

let package = Package(
    name: "WebPConverter",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "CWebP",
            cSettings: [.unsafeFlags(["-I\(webp)/include"])]
        ),
        .target(
            name: "ImageCore",
            dependencies: ["CWebP"],
            swiftSettings: [.unsafeFlags(["-Xcc", "-I\(webp)/include"])],
            linkerSettings: [.unsafeFlags(["\(webp)/lib/libwebp.a", "\(webp)/lib/libsharpyuv.a"])]
        ),
        .executableTarget(
            name: "WebPConverter",
            dependencies: ["ImageCore"],
            swiftSettings: [.unsafeFlags(["-Xcc", "-I\(webp)/include"])]
        ),
        .executableTarget(
            name: "webp-cli",
            dependencies: ["ImageCore"],
            swiftSettings: [.unsafeFlags(["-Xcc", "-I\(webp)/include"])]
        ),
    ]
)
