// swift-tools-version: 6.0
import PackageDescription

// NotchAtlas Measure: the observer task runner. Its own package so it can require macOS 15 while the libraries
// support macOS 13.
let package = Package(
  name: "NotchAtlasMeasure",
  platforms: [.macOS(.v15)],
  dependencies: [.package(path: "../..")],
  targets: [
    .executableTarget(
      name: "NotchAtlasMeasure",
      dependencies: [
        .product(name: "NotchAtlasCore", package: "atlas"),
        .product(name: "NotchAtlasMac", package: "atlas"),
      ])
  ]
)
