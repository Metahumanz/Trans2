// swift-tools-version: 5.9
import PackageDescription

// Local, app-owned copy of the transcribe.cpp Swift bindings and the
// prebuilt macOS xcframework from the upstream 0.6.0 release.
let package = Package(
    name: "TranscribeCpp",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "TranscribeCpp", targets: ["TranscribeCpp"]),
    ],
    targets: [
        .binaryTarget(
            name: "CTranscribe",
            path: "Artifacts/TranscribeCpp.xcframework"
        ),
        .target(
            name: "TranscribeCpp",
            dependencies: ["CTranscribe"],
            linkerSettings: [
                .linkedLibrary("c++"),
                .linkedLibrary("z"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Foundation"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
            ]
        ),
    ]
)
