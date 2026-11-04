// swift-tools-version: 6.0
import PackageDescription

// NotchedCore is Foundation only and builds on Linux. NotchedCapture (ScreenCaptureKit, AppKit) exists only when the
// manifest is evaluated on macOS. Notched depends on NotchAtlas only through NotchAtlasCore and NotchAtlasMac.

var targets: [Target] = [
  .target(name: "NotchedCore", dependencies: [.product(name: "NotchAtlasCore", package: "atlas")]),
  .testTarget(name: "NotchedCoreTests", dependencies: ["NotchedCore"]),
  .testTarget(name: "notchedTests", dependencies: ["notched", "NotchedCore"]),
]

var cliDependencies: [Target.Dependency] = [
  "NotchedCore", .product(name: "ArgumentParser", package: "swift-argument-parser"),
]

var products: [Product] = [
  .library(name: "NotchedCore", targets: ["NotchedCore"]),
  .executable(name: "notched", targets: ["notched"]),
  .executable(name: "notched-mcp", targets: ["notched-mcp"]),
]

#if os(macOS)
  products.append(.library(name: "NotchedCapture", targets: ["NotchedCapture"]))
  targets += [
    .target(
      name: "NotchedCapture",
      dependencies: ["NotchedCore", .product(name: "NotchAtlasMac", package: "atlas")]),
    .testTarget(name: "NotchedCaptureTests", dependencies: ["NotchedCapture"]),
    // measures ways of recording with the notch drawn in; run from capture/, never shipped
    .executableTarget(
      name: "notched-bench",
      dependencies: ["NotchedCapture", "NotchedCore", .product(name: "NotchAtlasMac", package: "atlas")]),
  ]
#endif

targets.append(.executableTarget(name: "notched", dependencies: cliDependencies))
targets.append(.executableTarget(name: "notched-mcp", dependencies: ["NotchedCore"]))

let package = Package(
  name: "Notched",
  platforms: [.macOS(.v15)],
  products: products,
  dependencies: [
    .package(path: "../atlas"),
    .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
  ],
  targets: targets
)
