// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EspadaVoz",
    platforms: [.iOS(.v18)],
    products: [.library(name: "EspadaVoz", targets: ["EspadaVoz"])],
    targets: [
        // fetch-runtime.sh builds it from Zyphra's code and Zonos/; the build scripts run that first.
        .binaryTarget(name: "ZonosVoice", path: "Runtime/zonos.xcframework"),
        .target(name: "EspadaVoz", dependencies: ["ZonosVoice"], resources: [.copy("Licencias")],
                linkerSettings: [.linkedLibrary("c++"), .linkedFramework("Accelerate")]),
        .testTarget(name: "EspadaVozTests", dependencies: ["EspadaVoz"])
    ],
    swiftLanguageModes: [.v5]
)
