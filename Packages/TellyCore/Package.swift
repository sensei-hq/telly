// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TellyCore",
    platforms: [.macOS(.v14), .tvOS(.v17)],
    products: [
        .library(name: "TellyCore", targets: ["TellyCore"]),
    ],
    targets: [
        .target(name: "TellyCore"),
        .testTarget(name: "TellyCoreTests", dependencies: ["TellyCore"],
                    resources: [.process("Fixtures")]),
    ]
)
