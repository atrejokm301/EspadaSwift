// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EspadaGemma",
    platforms: [.iOS(.v18)],
    products: [.library(name: "EspadaGemma", targets: ["EspadaGemma"])],
    targets: [
        // Google's LiteRT-LM, as they build it, held to this very file by its fingerprint. (Their own
        // Swift package brings a repository of 528 MB with it.)
        .binaryTarget(
            name: "CLiteRTLM",
            url: "https://github.com/google-ai-edge/LiteRT-LM/releases/download/v0.21.0/CLiteRTLM.xcframework.zip",
            checksum: "1bc82b9f478bd4dff4435adf8c23ebf499aa1891c44240a79476b916c7fa5ec5"
        ),
        .target(name: "EspadaGemma", dependencies: ["CLiteRTLM"], resources: [.copy("Licencias")]),
        .testTarget(name: "EspadaGemmaTests", dependencies: ["EspadaGemma"])
    ],
    swiftLanguageModes: [.v5]
)
