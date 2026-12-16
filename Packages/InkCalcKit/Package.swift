// swift-tools-version:5.9
// InkCalcKit: platform-independent engines for InkCalc.
// Everything here must compile on Linux (no UIKit/SwiftUI/PencilKit) so the
// math, recognition and document logic can be tested without a Mac.
import PackageDescription

// The browser playground build sets INKCALC_WASM=1: there the network weights
// come from the page, and a bundled resource would pull in full Foundation.
let wasm = Context.environment["INKCALC_WASM"] != nil

let package = Package(
    name: "InkCalcKit",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "MathEngine", targets: ["MathEngine"]),
        .library(name: "InkRecognition", targets: ["InkRecognition"]),
        .library(name: "NotebookCore", targets: ["NotebookCore"]),
    ],
    targets: [
        .target(name: "MathEngine"),
        .target(name: "InkRecognition",
                exclude: wasm ? ["Resources/symbol-net.bin"] : [],
                resources: wasm ? [] : [.copy("Resources/symbol-net.bin")]),
        .target(name: "NotebookCore", dependencies: ["MathEngine", "InkRecognition"]),
        .executableTarget(name: "inkeval", dependencies: ["InkRecognition"]),
        .testTarget(name: "MathEngineTests", dependencies: ["MathEngine"]),
        .testTarget(name: "InkRecognitionTests", dependencies: ["InkRecognition"]),
        .testTarget(name: "NotebookCoreTests", dependencies: ["NotebookCore", "MathEngine", "InkRecognition"]),
    ],
    swiftLanguageVersions: [.v5]
)
