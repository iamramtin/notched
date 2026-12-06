# Swift

Notched gives an app the outline of the notch, so a window, a mask, or a screenshot can follow the real shape instead of the rectangle macOS reports.

## Add the package

```swift
// Package.swift
.package(url: "https://github.com/iamramtin/notched", from: "0.4.0")
// target dependency
.product(name: "NotchedMac", package: "notched")
```

## Read the notch

```swift
import NotchedMac

@MainActor func placeOverNotch(_ window: NSWindow) {
  guard let notch = Notch.builtIn(allowSeed: true) else { return }  // no built-in display with a notch
  window.setFrame(notch.screenRect(padding: 64), display: true)
}
```

| Property | Meaning |
|---|---|
| `status` | `measured`, `seed`, or `reported`: how far to trust the outline |
| `source` | `profile`, or `reportedGeometry` when only macOS's rectangle is known |
| `ring(_:_:)` | The band between two offsets outside the outline, in panel pixels |
| `screenRect(padding:)` | A frame over the notch, in AppKit points |

Without `allowSeed`, a seed is never used and `status` stays `reported` until a measured profile exists.

## Next

- [Screenshots](swift-screenshots.md): draw the notch into a capture.
- [Products](swift-products.md): the lower-level libraries and when to use them.
- [Status ladder](definition.md#status): reported, seed, measured, corroborated, validated.

> Planned for 0.5.0: one product, `Notched`, with `ScreenShape(for:)`. It returns points, is never `nil`, works on any screen, and reports changes.
