// swift-tools-version: 6.0
import PackageDescription

// The Mimeo menu bar app. Its own package, so the app bundle and its signing stay apart from the libraries. The
// module is MimeoApp, not Mimeo: on a case-insensitive disk a Mimeo module would share its build folder with the
// mimeo command-line module. The bundle's executable is still called Mimeo.
let package = Package(
  name: "MimeoApp",
  platforms: [.macOS(.v15)],
  dependencies: [.package(path: "../..")],
  targets: [
    .executableTarget(
      name: "MimeoApp",
      dependencies: [
        .product(name: "MimeoCore", package: "capture"),
        .product(name: "MimeoCapture", package: "capture"),
      ])
  ]
)
