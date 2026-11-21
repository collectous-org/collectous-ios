// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Collectous",
    defaultLocalization: "en",
    platforms: [.iOS(.v13)],
    products: [.library(name: "Collectous", targets: ["Collectous"])],
    targets: [.target(name: "Collectous", path: "Sources/Collectous")]
)
