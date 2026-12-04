// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LastConvoy",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.executable(name: "LastConvoy", targets: ["ConvoyMac"])],
    targets: [
        .target(name: "ConvoyCore"),
        .target(name: "ConvoyKit", dependencies: ["ConvoyCore"]),
        .executableTarget(name: "ConvoyMac", dependencies: ["ConvoyKit"]),
        .executableTarget(name: "ConvoyChecks", dependencies: ["ConvoyCore"])
    ],
    swiftLanguageVersions: [.v5]
)
