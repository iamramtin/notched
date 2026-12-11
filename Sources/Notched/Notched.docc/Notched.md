# ``Notched``

A screen's notch in points, labelled with how far to trust it.

## Overview

``ScreenShape`` is the one product an app needs. It gives the outline of a screen's cut-out from the most trusted published profile, or the rectangle macOS reports when there is none, and every value says which with ``ScreenShape/trust``. It is never nil for a real screen: a screen without a cut-out has ``ScreenShape/cutout`` `.none` and empty geometry.

```swift
import AppKit
import Notched

@MainActor func maskNotch(_ view: NSView) {
  let shape = ScreenShape(for: view.window?.screen ?? NSScreen.main!)
  view.layer?.mask = shape.cutoutLayer(outset: 6)
  print(shape.trust)  // systemReported, seed, or measured
}
```

Geometry is in points from the screen's top-left, y down. Pixels appear only in the screenshot calls, ``ScreenShape/coverage(for:)`` and ``ScreenShape/applied(to:)``. ``ScreenShape/model(_:mode:allowSeed:)`` needs no screen, so it works in CI, in tests, and on Linux.

## Topics

### The shape of a screen

- ``ScreenShape``
- ``ScreenShape/init(for:allowSeed:)``
- ``ScreenShape/builtIn``
- ``ScreenShape/changes``
- ``ScreenShape/model(_:mode:allowSeed:)``

### How far to trust it

- ``ScreenShape/Trust``
- ``ScreenShape/Cutout``
- ``ScreenShape/profileID``
- ``ScreenShape/profileDigest``

### Geometry in points

- ``ScreenShape/notchPath(outset:)``
- ``ScreenShape/notchRing(inner:outer:)``
- ``ScreenShape/cutoutLayer(outset:)``
- ``ScreenShape/cutoutRect``
- ``ScreenShape/swiftUIShape``
- ``ScreenShape/cutoutOutline(outset:)``
- ``ScreenShape/cutoutRingOutline(inner:outer:)``
- ``ScreenShape/visibleOutline()``
- ``ScreenShape/visiblePath()``

### Screenshots

- ``ScreenShape/coverage(for:)``
- ``ScreenShape/applied(to:)``
- ``ScreenShape/coverageAlpha(width:height:)``
