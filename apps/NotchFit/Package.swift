// swift-tools-version: 6.0
import PackageDescription

// NotchFit: a hand fit of the notch and the panel's corners, set pixel by pixel; and the edge check of a profile on the
// whole screen. A hand fit is set in a window over the notch. Its own package, like Notched Measure, so
// the libraries carry no dependency only the app needs.
let package = Package(
  name: "NotchFit",
  platforms: [.macOS(.v13)],
  dependencies: [.package(name: "notched", path: "../..")],
  targets: [
    .executableTarget(
      name: "NotchFit",
      dependencies: [
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchedProfiles", package: "notched"),
        .product(name: "NotchFitCore", package: "notched"),
      ]),
    .testTarget(
      name: "NotchFitTests",
      dependencies: [
        "NotchFit",
        .product(name: "NotchedCore", package: "notched"),
        .product(name: "NotchedMac", package: "notched"),
        .product(name: "NotchedProfiles", package: "notched"),
        .product(name: "NotchFitCore", package: "notched"),
      ]),
  ]
)
