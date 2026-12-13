// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PromptFloat",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PromptFloat", targets: ["PromptFloat"])
    ],
    targets: [
        .executableTarget(
            name: "PromptFloat",
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Carbon"),
                .linkedFramework("Security"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(
            name: "PromptFloatTests",
            dependencies: ["PromptFloat"]
        )
    ],
    swiftLanguageModes: [.v5]
)
