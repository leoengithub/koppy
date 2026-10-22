// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Koppy",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Koppy", targets: ["Koppy"])],
    targets: [
        .target(name: "KoppyCore"),
        .executableTarget(name: "Koppy", dependencies: ["KoppyCore"], path: "Sources/KoppyApp"),
        .executableTarget(name: "KoppyCoreChecks", dependencies: ["KoppyCore"], path: "Checks")
    ]
)
