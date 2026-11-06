// swift-tools-version: 6.0
import PackageDescription

// Two small programs built on Notched: NotchHalo, a ring of light around the notch, and mask-png, which draws the
// notch into a screenshot. A package of its own, so the libraries carry no dependency only the samples need.
let package = Package(
  name: "NotchedExamples",
  platforms: [.macOS(.v13)],
  dependencies: [
    .package(name: "notched", path: ".."),
    .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
  ],
  targets: [
    .executableTarget(
      name: "NotchHalo",
      dependencies: [
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedDesign", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchedSwiftUI", package: "notched"),
      ],
      path: "NotchHalo"),
    .executableTarget(
      name: "mask-png",
      dependencies: [
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "ArgumentParser", package: "swift-argument-parser"),
      ],
      path: "mask-png"),
    .testTarget(
      name: "ExamplesTests",
      dependencies: [
        "NotchHalo", "mask-png",
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedDesign", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchedSwiftUI", package: "notched"),
      ],
      path: "Tests/ExamplesTests"),
  ]
)
