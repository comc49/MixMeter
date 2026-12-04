// swift-tools-version: 6.0
import PackageDescription

// All of the app's real code lives in this package, in two targets:
//
//   MixAnalysis  Pure maths: samples in, band levels and warnings out.
//                No microphone, no UI, so it is easy to unit test.
//   MixMeterUI   Microphone capture and the SwiftUI screens.
//
// macOS is listed as a platform only so that `swift build` and `swift test`
// work on a Mac without Xcode. The shipped app is iOS only.
let package = Package(
    name: "MixMeterKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "MixMeterUI", targets: ["MixMeterUI"]),
    ],
    targets: [
        .target(name: "MixAnalysis"),
        .target(name: "MixMeterUI", dependencies: ["MixAnalysis"]),
        .testTarget(name: "MixAnalysisTests", dependencies: ["MixAnalysis"]),
    ]
)
