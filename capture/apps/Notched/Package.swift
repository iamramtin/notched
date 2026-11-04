// swift-tools-version: 6.0
import PackageDescription

// The Notched menu bar app. Its own package, so the app bundle and its signing stay apart from the libraries. The
// module is NotchedApp, not Notched: on a case-insensitive disk a Notched module would share its build folder with the
// notched command-line module. The bundle's executable is still called Notched.
let package = Package(
  name: "NotchedApp",
  platforms: [.macOS(.v15)],
  dependencies: [.package(path: "../..")],
  targets: [
    .executableTarget(
      name: "NotchedApp",
      dependencies: [
        .product(name: "NotchedCore", package: "capture"),
        .product(name: "NotchedCapture", package: "capture"),
      ])
  ]
)
