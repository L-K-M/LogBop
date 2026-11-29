// swift-tools-version: 5.9
import PackageDescription

var products: [Product] = [
    .library(name: "LogViewerCore", targets: ["LogViewerCore"]),
]
var targets: [Target] = [
    .target(name: "LogViewerCore"),
    .testTarget(name: "LogViewerCoreTests", dependencies: ["LogViewerCore"]),
]

#if os(macOS)
products += [
    .library(name: "LogViewerUI", targets: ["LogViewerUI"]),
    .executable(name: "LogBop", targets: ["LogBop"]),
]
targets += [
    .target(name: "LogViewerUI", dependencies: ["LogViewerCore"]),
    .executableTarget(name: "LogBop", dependencies: ["LogViewerCore", "LogViewerUI"]),
    .testTarget(name: "LogBopTests", dependencies: ["LogBop", "LogViewerCore", "LogViewerUI"]),
]
#endif

let package = Package(
    name: "LogBop",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
