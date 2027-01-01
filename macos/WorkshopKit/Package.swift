// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WorkshopKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "WorkshopKit", targets: ["DiagCore", "DiagTransport", "BMWCore", "WorkshopStore"]),
        .library(name: "ECUSimCore", targets: ["ECUSimCore"]),
        .executable(name: "ecusim", targets: ["ecusim"]),
    ],
    targets: [
        .target(name: "DiagCore", resources: [.process("Resources")]),
        .target(name: "DiagTransport", dependencies: ["DiagCore"]),
        .target(name: "BMWCore", dependencies: ["DiagCore", "DiagTransport"]),
        .target(name: "WorkshopStore", dependencies: ["DiagCore", "DiagTransport"]),
        .target(name: "ECUSimCore", dependencies: ["DiagCore", "DiagTransport"]),
        .executableTarget(name: "ecusim", dependencies: ["ECUSimCore"]),
        .testTarget(name: "DiagCoreTests", dependencies: ["DiagCore"]),
        .testTarget(name: "DiagTransportTests", dependencies: ["DiagCore", "DiagTransport", "BMWCore", "ECUSimCore", "WorkshopStore"]),
    ]
)
