# Swift

For app developers who draw around the notch or into screenshots. `ScreenShape` gives the outline of a screen's cut-out in points, so a window, a mask, or a screenshot follows the real shape instead of the rectangle macOS reports.

## Add the package

```swift
// Package.swift
.package(url: "https://github.com/iamramtin/notched", from: "0.5.0")
// target dependency
.product(name: "Notched", package: "notched")
```

## Read the shape

```swift
import AppKit
import Notched

@MainActor func placeOverNotch(_ window: NSWindow) {
  let shape = ScreenShape(for: window.screen!)
  guard shape.cutout == .notch else { return }
  window.setFrame(shape.cutoutRect.insetBy(dx: -32, dy: 0), display: true)
}
```

| Member | Meaning |
|---|---|
| `cutout` | `none`, `notch`, or `hole` |
| `trust` | `systemReported`, `seed`, or `measured(errorPixels:)`: how far to trust the outline |
| `profileID`, `profileDigest` | The profile the outline comes from; nil for the reported rectangle |
| `notchPath(outset:)` | The outline in points, from the screen's top-left, y down |
| `notchRing(inner:outer:)` | The band between two outsets, in points; fill it with the nonzero rule |
| `cutoutLayer(outset:)` | A `CAShapeLayer` the size of the screen, for a mask or an overlay |
| `cutoutRect` | A frame over the cut-out, in AppKit global points |
| `swiftUIShape` | The outline as a SwiftUI `Shape` |

`ScreenShape.builtIn` is the built-in display's shape, nil only when there is none. `for await shape in ScreenShape.changes` sends it again after every mode or display change. Seeds are allowed by default and labelled `seed`; pass `allowSeed: false` to keep to measured profiles and the reported rectangle.

## Screenshots

```swift
let shape = ScreenShape.model("Mac17,2", mode: CGSize(width: 3024, height: 1964))!
let copy = shape.applied(to: capture)  // the notch drawn in black at the capture's pixel size
let mask = shape.coverage(for: CGSize(width: capture.width, height: capture.height))  // 255 = hidden
```

`model(_:mode:)` needs no screen, so it works in CI, in tests, and on Linux, where `cutoutOutline(outset:)` and `coverageAlpha(width:height:)` give the same geometry without CoreGraphics. It is nil for a model that no published profile outlines yet.

## Products

| Product | Platforms | Purpose |
|---|---|---|
| `Notched` | macOS, Linux | `ScreenShape`: the one product an app needs |
| `NotchedCore` | macOS, Linux | Profiles, canonical JSON and digests, coordinate transforms, coverage, reduction |
| `NotchedDesign` | macOS, Linux | Offsets, rings, smooth unions, clearance, morphs, fits |
| `NotchedProfiles` | macOS, Linux | The published profiles and the model catalogue |
| `NotchFitCore` | macOS, Linux | The logic of a hand fit |
| `NotchedMac` | macOS | Display identification, what macOS reports, and the deprecated `Notch` |
| `NotchedSwiftUI`, `NotchedAppKit` | macOS | `Shape`, `CGPath`, and `CAShapeLayer` adapters |

Notched is 0.x: a minor release may break callers, and the [changelog](../CHANGELOG.md) lists each break. The supported surface is the command line and MCP contracts and, from 0.5.0, `ScreenShape`; the other products carry no promise. Adding the package also resolves `swift-argument-parser`, which only the command line links.

`Notch` from `NotchedMac` is deprecated and goes at 1.0:

| `Notch` | `ScreenShape` |
|---|---|
| `Notch.builtIn(allowSeed: true)` | `ScreenShape.builtIn` or `ScreenShape(for: screen)` |
| `notch.status`, `notch.source` | `shape.trust`, `shape.profileID` |
| `try notch.ring(6, 14)` (pixels) | `shape.notchRing(inner: 3, outer: 7)` (points) |
| `notch.screenRect(padding: 64)` | `shape.cutoutRect.insetBy(dx: -32, dy: 0)` |
| `coverageRaster(_:mode:)` | `shape.coverage(for:)` |

The [status ladder](definition.md) explains reported, seed, measured, corroborated, and validated.
