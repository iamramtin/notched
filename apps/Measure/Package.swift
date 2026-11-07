// swift-tools-version: 6.0
import PackageDescription

// Notched Measure: the observer task runner. Its own package so it can require macOS 15 while the libraries
// support macOS 13.
let package = Package(
  name: "NotchedMeasure",
  platforms: [.macOS(.v15)],
  dependencies: [.package(name: "notched", path: "../..")],
  targets: [
    .executableTarget(
      name: "NotchedMeasure",
      dependencies: [
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
      ]),
    .testTarget(
      name: "NotchedMeasureTests",
      dependencies: [
        "NotchedMeasure",
        .product(name: "NotchedCore", package: "notched"),
      ]),
  ]
)
