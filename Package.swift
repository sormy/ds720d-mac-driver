// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ds720d-mac-driver",
    platforms: [.macOS("10.15.4")],
    targets: [
        .target(name: "DS720D"),
        .executableTarget(name: "ds720d-relay", dependencies: ["DS720D"]),
        .executableTarget(name: "ds720d-module", dependencies: ["DS720D"]),
        .testTarget(name: "DS720DTests", dependencies: ["DS720D"]),
        .testTarget(name: "ModuleTests", dependencies: ["ds720d-module"]),
    ]
)
