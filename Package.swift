// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "F509Bar",
    platforms: [.macOS(.v15)], // UpdateKit needs 15
    dependencies: [.package(url: "https://github.com/rsalesas/UpdateKit.git", from: "0.7.0")],
    targets: [
        .target(name: "F509Kit"),
        .executableTarget(name: "F509Bar", dependencies: [
            "F509Kit",
            .product(name: "UpdateKit", package: "UpdateKit"),
            .product(name: "UpdateKitUI", package: "UpdateKit"),
        ]),
        .testTarget(name: "F509KitTests", dependencies: ["F509Kit"]),
        .testTarget(name: "F509BarTests", dependencies: ["F509Bar", "F509Kit"]),
    ]
)
