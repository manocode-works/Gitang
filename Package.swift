// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Gitang",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Gitang", targets: ["Gitang"])],
    targets: [.executableTarget(name: "Gitang", path: "Sources/Gitang")]
)
