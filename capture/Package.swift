// swift-tools-version: 6.0
import PackageDescription

// MimeoCore is Foundation only and builds on Linux. MimeoCapture (ScreenCaptureKit, AppKit) exists only when the
// manifest is evaluated on macOS. Mimeo depends on NotchAtlas only through NotchAtlasCore and NotchAtlasMac.

var targets: [Target] = [
  .target(name: "MimeoCore", dependencies: [.product(name: "NotchAtlasCore", package: "atlas")]),
  .testTarget(name: "MimeoCoreTests", dependencies: ["MimeoCore"]),
  .testTarget(name: "mimeoTests", dependencies: ["mimeo", "MimeoCore"]),
]

var cliDependencies: [Target.Dependency] = [
  "MimeoCore", .product(name: "ArgumentParser", package: "swift-argument-parser"),
]

var products: [Product] = [
  .library(name: "MimeoCore", targets: ["MimeoCore"]),
  .executable(name: "mimeo", targets: ["mimeo"]),
  .executable(name: "mimeo-mcp", targets: ["mimeo-mcp"]),
]

#if os(macOS)
  products.append(.library(name: "MimeoCapture", targets: ["MimeoCapture"]))
  targets += [
    .target(
      name: "MimeoCapture",
      dependencies: ["MimeoCore", .product(name: "NotchAtlasMac", package: "atlas")]),
    .testTarget(name: "MimeoCaptureTests", dependencies: ["MimeoCapture"]),
    // measures ways of recording with the notch drawn in; run from capture/, never shipped
    .executableTarget(
      name: "mimeo-bench",
      dependencies: ["MimeoCapture", "MimeoCore", .product(name: "NotchAtlasMac", package: "atlas")]),
  ]
#endif

targets.append(.executableTarget(name: "mimeo", dependencies: cliDependencies))
targets.append(.executableTarget(name: "mimeo-mcp", dependencies: ["MimeoCore"]))

let package = Package(
  name: "Mimeo",
  platforms: [.macOS(.v15)],
  products: products,
  dependencies: [
    .package(path: "../atlas"),
    .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
  ],
  targets: targets
)
