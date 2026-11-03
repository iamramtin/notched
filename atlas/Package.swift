// swift-tools-version: 6.0
import PackageDescription

// NotchAtlasCore and NotchAtlasDesign are Foundation only and build on Linux. The Mac, SwiftUI, and AppKit adapters
// exist only when the manifest is evaluated on macOS, so `swift build` and `swift test` on Linux cover exactly the
// portable modules.

var products: [Product] = [
  .library(name: "NotchAtlasCore", targets: ["NotchAtlasCore"]),
  .library(name: "NotchAtlasDesign", targets: ["NotchAtlasDesign"]),
  .executable(name: "notchatlas", targets: ["notchatlas"]),
]

var targets: [Target] = [
  .target(name: "NotchAtlasCore"),
  .target(name: "NotchAtlasDesign", dependencies: ["NotchAtlasCore"]),
  .testTarget(name: "NotchAtlasCoreTests", dependencies: ["NotchAtlasCore"], resources: [.copy("Resources")]),
  .testTarget(name: "NotchAtlasDesignTests", dependencies: ["NotchAtlasCore", "NotchAtlasDesign"]),
  .testTarget(name: "notchatlasTests", dependencies: ["notchatlas"]),
]

var cliDependencies: [Target.Dependency] = [
  "NotchAtlasCore", "NotchAtlasDesign", .product(name: "ArgumentParser", package: "swift-argument-parser"),
]

#if os(macOS)
  products += [
    .library(name: "NotchAtlasMac", targets: ["NotchAtlasMac"]),
    .library(name: "NotchAtlasSwiftUI", targets: ["NotchAtlasSwiftUI"]),
    .library(name: "NotchAtlasAppKit", targets: ["NotchAtlasAppKit"]),
  ]
  targets += [
    .target(name: "NotchAtlasMac", dependencies: ["NotchAtlasCore"]),
    .target(name: "NotchAtlasSwiftUI", dependencies: ["NotchAtlasCore", "NotchAtlasDesign"]),
    .target(name: "NotchAtlasAppKit", dependencies: ["NotchAtlasCore", "NotchAtlasDesign"]),
    .testTarget(name: "NotchAtlasMacTests", dependencies: ["NotchAtlasMac"]),
    .testTarget(
      name: "NotchAtlasSwiftUITests", dependencies: ["NotchAtlasCore", "NotchAtlasDesign", "NotchAtlasSwiftUI"]),
    .testTarget(
      name: "NotchAtlasAppKitTests", dependencies: ["NotchAtlasCore", "NotchAtlasDesign", "NotchAtlasAppKit"]),
  ]
  cliDependencies.append("NotchAtlasMac")
#endif

targets.append(.executableTarget(name: "notchatlas", dependencies: cliDependencies))

let package = Package(
  name: "NotchAtlas",
  platforms: [.macOS(.v13)],
  products: products,
  dependencies: [.package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0")],
  targets: targets
)
