// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ds720d-mac-driver",
    platforms: [.macOS(.v14)],
    products: [.library(name: "ESCL", targets: ["ESCL"])],
    targets: [
        .target(name: "DS720D"),
        .target(name: "ESCL"),
        .executableTarget(name: "ds720d-probe", dependencies: ["DS720D"]),
        .executableTarget(name: "ds720d-relay", dependencies: ["DS720D"]),
        .executableTarget(name: "ds720d-agent", dependencies: ["DS720D", "ESCL"]),
        .testTarget(name: "DS720DTests", dependencies: ["DS720D"]),
        .testTarget(name: "ESCLTests", dependencies: ["ESCL"]),
        .testTarget(name: "AgentTests", dependencies: ["ds720d-agent"]),
    ]
)
