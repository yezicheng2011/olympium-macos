// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OlympiumMac",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "OlympiumMac", targets: ["OlympiumMac"])
    ],
    targets: [
        .executableTarget(
            name: "OlympiumMac",
            path: "Sources/OlympiumMac"
        )
    ]
)
