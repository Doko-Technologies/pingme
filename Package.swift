// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PingMe",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "PingMe", targets: ["PingMe"])],
    targets: [
        .target(name: "PingMeCore"),
        .executableTarget(name: "PingMe", dependencies: ["PingMeCore"], path: "mac",
                          exclude: ["Info.plist", "build.sh"]),
        .testTarget(name: "PingMeCoreTests", dependencies: ["PingMeCore"]),
        .testTarget(name: "PingMeAppTests", dependencies: ["PingMe"])
    ]
)
