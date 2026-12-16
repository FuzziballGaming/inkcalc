// swift-tools-version:5.9
// Browser playground: InkCalc's recognizer and math engine compiled to
// WebAssembly. Built in CI (.github/workflows/playground.yml) with the
// Swift SDK for WebAssembly; the page is Playground/web/index.html.
import PackageDescription

let exports = ["ink_alloc", "ink_free", "ink_load_net", "ink_recognize", "ink_result_ptr", "ink_set_angle_degrees"]

let package = Package(
    name: "InkPlayground",
    dependencies: [.package(path: "../Packages/InkCalcKit")],
    targets: [
        .executableTarget(
            name: "InkPlayground",
            dependencies: [
                .product(name: "InkRecognition", package: "InkCalcKit"),
                .product(name: "MathEngine", package: "InkCalcKit"),
                .product(name: "NotebookCore", package: "InkCalcKit"),
            ],
            linkerSettings: [
                .unsafeFlags(["-Xclang-linker", "-mexec-model=reactor", "-Xlinker", "--strip-all"] + exports.flatMap { ["-Xlinker", "--export=\($0)"] },
                             .when(platforms: [.wasi])),
            ]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
