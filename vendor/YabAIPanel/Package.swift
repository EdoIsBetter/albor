// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AlborYabPanel",
    platforms: [.macOS("15.5")],
    products: [.library(name: "AlborYabPanel", targets: ["AlborYabPanel", "YabDesign"])],
    targets: [
        .target(name: "YabDesign", path: "Sources/YabDesign", swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "AlborYabPanel", dependencies: ["YabDesign"], path: "Adapters",
                swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
