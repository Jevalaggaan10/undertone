// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Undertone",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Undertone", targets: ["Undertone"]),
        .executable(name: "undertone-cli", targets: ["undertone-cli"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8"),
    ],
    targets: [
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b13710/llama-b13710-xcframework.zip",
            checksum: "c76bbe9e3cef358e4f3fe6bebd475e4cd03c95dc05ce8fdf91049d41fbaf50b0"),
        .target(name: "UndertoneCore", dependencies: ["llama", .product(name: "FluidAudio", package: "FluidAudio")],
                linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "Undertone", dependencies: ["UndertoneCore"]),
        .executableTarget(name: "undertone-cli", dependencies: ["UndertoneCore"]),
        .testTarget(name: "UndertoneCoreTests", dependencies: ["UndertoneCore"]),
    ],
    swiftLanguageModes: [.v5]
)
