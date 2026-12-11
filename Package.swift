// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PingMe",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "PingMe", targets: ["PingMe"])],
    targets: [
        .target(name: "PingMeCore"),
        .executableTarget(name: "PingMe", dependencies: ["PingMeCore"], path: "mac",
                          exclude: ["Info.plist", "build.sh", "install.sh"]),
        .target(name: "PingMeEvaluation", dependencies: ["PingMeCore"], path: "scripts",
                exclude: ["Evaluate.swift", "evaluate.sh"]),
        .testTarget(name: "PingMeCoreTests", dependencies: ["PingMeCore", "PingMeEvaluation"]),
        .testTarget(name: "PingMeAppTests", dependencies: ["PingMe"], resources: [.copy("Fixtures")])
    ]
)
