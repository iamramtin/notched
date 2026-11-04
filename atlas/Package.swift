// swift-tools-version: 6.0
import PackageDescription

// NotchAtlasCore and NotchAtlasDesign are Foundation only and build on Linux. The Mac, SwiftUI, and AppKit adapters
// exist only when the manifest is evaluated on macOS, so `swift build` and `swift test` on Linux cover exactly the
// portable modules.

var products: [Product] = [
  .library(name: "NotchAtlasCore", targets: ["NotchAtlasCore"]),
  .library(name: "NotchAtlasDesign", targets: ["NotchAtlasDesign"]),
  .executable(name: "notchatlas", targets: ["notchatlas"]),
  .executable(name: "notchatlas-mcp", targets: ["notchatlas-mcp"]),
]

var targets: [Target] = [
  .target(name: "NotchAtlasCore"),
  .target(name: "NotchAtlasDesign", dependencies: ["NotchAtlasCore"]),
  .testTarget(name: "NotchAtlasCoreTests", dependencies: ["NotchAtlasCore"], resources: [.copy("Resources")]),
  .testTarget(name: "NotchAtlasDesignTests", dependencies: ["NotchAtlasCore", "NotchAtlasDesign"]),
  .testTarget(name: "notchatlasTests", dependencies: ["notchatlas", "notchatlas-mcp"]),
]

var cliDependencies: [Target.Dependency] = [
  "NotchAtlasCore", "NotchAtlasDesign", "NotchAtlasTools",
  .product(name: "ArgumentParser", package: "swift-argument-parser"),
]
// the operations the command line and the MCP server share
var toolsDependencies: [Target.Dependency] = ["NotchAtlasCore", "NotchAtlasDesign"]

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
  toolsDependencies.append("NotchAtlasMac")
#endif

targets += [
  .target(name: "NotchAtlasTools", dependencies: toolsDependencies),
  .executableTarget(name: "notchatlas", dependencies: cliDependencies),
  .executableTarget(name: "notchatlas-mcp", dependencies: ["NotchAtlasCore", "NotchAtlasTools"]),
  .testTarget(
    name: "NotchAtlasToolsTests", dependencies: ["NotchAtlasCore", "NotchAtlasDesign", "NotchAtlasTools"]),
]

let package = Package(
  name: "NotchAtlas",
  platforms: [.macOS(.v13)],
  products: products,
  dependencies: [.package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0")],
  targets: targets
)
