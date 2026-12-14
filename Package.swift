// swift-tools-version: 6.0
import PackageDescription

// NotchedCore, NotchedDesign, NotchedProfiles, and NotchFitCore are Foundation only and build on Linux. The Mac, SwiftUI, and AppKit adapters
// exist only when the manifest is evaluated on macOS, so `swift build` and `swift test` on Linux cover exactly the
// portable modules.

var products: [Product] = [
  // the one product an app needs: ScreenShape
  .library(name: "Notched", targets: ["Notched"]),
  .library(name: "NotchedCore", targets: ["NotchedCore"]),
  .library(name: "NotchedDesign", targets: ["NotchedDesign"]),
  .library(name: "NotchedProfiles", targets: ["NotchedProfiles"]),
  .library(name: "NotchFitCore", targets: ["NotchFitCore"]),
  .executable(name: "notched", targets: ["NotchedCLI"]),
  .executable(name: "notched-mcp", targets: ["notched-mcp"]),
]

var targets: [Target] = [
  .target(name: "NotchedCore"),
  .target(name: "NotchedDesign", dependencies: ["NotchedCore"]),
  // the published profiles and the model catalogue, shipped as resources
  .target(name: "NotchedProfiles", dependencies: ["NotchedCore"], resources: [.copy("Profiles"), .copy("Catalogue")]),
  // the logic behind apps/NotchFit: parameters, pointer zones, dots, contour, and the hand-fit profile
  .target(name: "NotchFitCore", dependencies: ["NotchedCore", "NotchedDesign"]),
  .testTarget(name: "NotchedCoreTests", dependencies: ["NotchedCore", "NotchedDesign"], resources: [.copy("Resources")]),
  // pictures built in memory (and, on macOS, encoded by ImageIO) for tests; not a product
  .target(name: "NotchedTestSupport", dependencies: ["NotchedCore", "NotchedDesign"], path: "Tests/Support"),
  .testTarget(name: "NotchedDesignTests", dependencies: ["NotchedCore", "NotchedDesign", "NotchedTestSupport"]),
  .testTarget(name: "NotchedProfilesTests", dependencies: ["NotchedCore", "NotchedProfiles"]),
  .testTarget(name: "NotchFitCoreTests", dependencies: ["NotchedCore", "NotchedDesign", "NotchFitCore"]),
  .testTarget(name: "notchedTests", dependencies: ["NotchedCLI", "notched-mcp", "NotchedCore", "NotchedDesign", "NotchedTools", "NotchedTestSupport"]),
]

var cliDependencies: [Target.Dependency] = [
  "NotchedCore", "NotchedDesign", "NotchedTools",
  .product(name: "ArgumentParser", package: "swift-argument-parser"),
]
// the operations the command line and the MCP server share
var toolsDependencies: [Target.Dependency] = ["NotchedCore", "NotchedDesign", "NotchedProfiles"]
var toolsTestDependencies: [Target.Dependency] = ["NotchedCore", "NotchedDesign", "NotchedTools", "NotchedTestSupport"]
// ScreenShape: the portable part builds on Linux; NSScreen, CGPath, layers, and screenshots need NotchedMac
var umbrellaDependencies: [Target.Dependency] = ["NotchedCore", "NotchedDesign", "NotchedProfiles"]

#if os(macOS)
  products += [
    .library(name: "NotchedMac", targets: ["NotchedMac"]),
    .library(name: "NotchedSwiftUI", targets: ["NotchedSwiftUI"]),
    .library(name: "NotchedAppKit", targets: ["NotchedAppKit"]),
  ]
  targets += [
    .target(name: "NotchedMac", dependencies: ["NotchedCore", "NotchedDesign", "NotchedProfiles"]),
    .target(name: "NotchedSwiftUI", dependencies: ["NotchedCore", "NotchedDesign"]),
    .target(name: "NotchedAppKit", dependencies: ["NotchedCore", "NotchedDesign"]),
    .testTarget(
      name: "NotchedMacTests",
      dependencies: ["Notched", "NotchedCore", "NotchedDesign", "NotchedMac", "NotchedTestSupport"]),
    .testTarget(
      name: "NotchedSwiftUITests", dependencies: ["NotchedCore", "NotchedDesign", "NotchedSwiftUI"]),
    .testTarget(
      name: "NotchedAppKitTests", dependencies: ["NotchedCore", "NotchedDesign", "NotchedAppKit"]),
  ]
  cliDependencies.append("NotchedMac")
  toolsDependencies.append("NotchedMac")
  toolsTestDependencies.append("NotchedMac")
  umbrellaDependencies.append("NotchedMac")
#endif

targets += [
  .target(name: "Notched", dependencies: umbrellaDependencies),
  .testTarget(
    name: "ScreenShapeTests", dependencies: ["Notched", "NotchedCore", "NotchedProfiles"],
    path: "Tests/ScreenShapeTests"),
  .target(name: "NotchedTools", dependencies: toolsDependencies),
  // the `notched` command; a module named notched would share its build folder with Notched on a case-insensitive disk
  .executableTarget(name: "NotchedCLI", dependencies: cliDependencies),
  .executableTarget(name: "notched-mcp", dependencies: ["NotchedCore", "NotchedTools"]),
  .testTarget(name: "NotchedToolsTests", dependencies: toolsTestDependencies),
]

let package = Package(
  name: "Notched",
  platforms: [.macOS(.v13)],
  products: products,
  dependencies: [.package(url: "https://github.com/apple/swift-argument-parser", from: "1.6.0")],
  targets: targets
)
