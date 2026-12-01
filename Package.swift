// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Inkdeck",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21")
    ],
    targets: [
        .executableTarget(name: "Inkdeck", dependencies: ["ZIPFoundation"]),
        .testTarget(name: "InkdeckTests", dependencies: ["Inkdeck", "ZIPFoundation"],
                    resources: [.copy("Fixtures")])
    ]
)
