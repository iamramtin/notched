# ScreenShape: Notched's one-call surface

For contributors and app developers who want the reasons behind `ScreenShape`. Approved design, built for Notched 0.5.0, stable at 1.0. [`swift.md`](swift.md) is the how-to.

## Goal

| | Today (0.4) | Target |
|---|---|---|
| Steps for an app | 10: package line, two products, 2 or 3 imports, main-actor call, an unexplained `nil`, read `status` and `source`, convert panel pixels with 3 calls, watch for screen changes | 1 package line, 1 product, 1 call |
| Result on a Mac without a profile | `nil` or a rectangle in pixels | A shape in points, labelled `systemReported` |
| Screens | built-in only | any `NSScreen` |
| Changes | none | `AsyncStream` |

## Surface

```swift
.product(name: "Notched", package: "notched")   // umbrella: re-exports what ScreenShape needs

public struct ScreenShape: Sendable, Equatable {
  public init(for screen: NSScreen, allowSeed: Bool = true)
  public static var builtIn: ScreenShape? { get }               // nil only when there is no built-in display
  public static func model(_ id: String, mode: CGSize? = nil, allowSeed: Bool = true) -> ScreenShape?   // CI, tests, Linux

  public enum Cutout: Sendable { case none, notch, hole }
  public enum Trust: Sendable, Comparable { case systemReported, seed, measured(errorPixels: Double) }
  public let cutout: Cutout
  public let trust: Trust
  public let profileID: String?
  public let profileDigest: String?
  public let size: CGSize                     // the screen in points
  public var hasCutout: Bool { get }           // cutout != .none
  public var safeAreaTop: CGFloat { get }      // points under the top edge the cut-out takes; 0 with none

  // geometry in points, local to the screen's top-left; empty when cutout == .none
  public func notchPath(outset: CGFloat = 0) -> CGPath
  public func notchRing(inner: CGFloat, outer: CGFloat) -> CGPath
  public func cutoutLayer(outset: CGFloat = 0) -> CAShapeLayer
  public func visiblePath() -> CGPath         // the visible area; see visibleOutline()
  public var cutoutRect: CGRect { get }        // AppKit global coordinates, for a window frame

  // screenshots, in pixels
  public func coverage(for pixelSize: CGSize) -> CGImage   // 8-bit alpha, 255 = hidden
  public func applied(to screenshot: CGImage) -> CGImage

  public static var changes: AsyncStream<ScreenShape> { get }

  // portable (Linux too): the same geometry without CoreGraphics
  public func cutoutOutline(outset: CGFloat = 0) -> [[CGPoint]]
  public func cutoutRingOutline(inner: CGFloat, outer: CGFloat) -> [[CGPoint]]
  public func coverageAlpha(width: Int, height: Int) -> [UInt8]
  public func visibleOutline() -> [[CGPoint]]   // the visible area: panel with rounded corners, notch cut out
}
extension ScreenShape { public var swiftUIShape: some Shape { get } }
```

## Rules

- Never returns `nil` for a real screen. The floor is the rectangle macOS reports, with `trust: .systemReported`.
- `trust` comes with every value, so a seed can never be shown as a measurement.
- Points out, pixels only for screenshot calls. No typed pixel spaces in the surface.
- No `NotchedError` in signatures. The call cannot fail. `model(_:)` returns `nil` for an unknown identifier.
- Everything else (`Notch`, `DesignPath`, typed spaces, the fitting code) stays under the per-module products, with no stability promise (decision 8).

## Decisions

| # | Question | Decision |
|---|---|---|
| 1 | `model(_:)` by model identifier alone; the profile key also needs the display vendor and product | The most trusted published profile for the model gives the key. With none the result is nil: without a screen there is no reported rectangle, and the model catalogue stays out of geometry (a test holds that boundary) |
| 2 | A Mac without a notch | `cutout: .none` with empty geometry, `hasCutout` false, and `safeAreaTop` 0, so placement needs no special case. `trust` is `measured` when a published `none` profile or the model catalogue's `expectedCutout: none` states the model has none, and `systemReported` when nothing does (an external display, an unlisted Mac). `model(_:)` answers a catalogued no-cut-out model from the catalogue's panel. A display that reports a cut-out is never overruled by the catalogue |
| 3 | Should `trust` carry the profile digest | Yes, as `profileDigest`, beside `profileID` |
| 4 | `@MainActor` | `init(for:)`, `builtIn`, and `changes` read the screens, so are main-actor. `model(_:)` and the geometry are nonisolated |
| 5 | Linux | `model(_:)`, `cutoutOutline`, `cutoutRingOutline`, `visibleOutline`, `cutoutRect`, and `coverageAlpha` work on Linux. `CGPath`, `CGImage`, `NSScreen`, and layers exist on macOS only, so `notchPath`, `visiblePath`, `coverage(for:)`, `applied(to:)`, `init(for:)`, `changes`, and `cutoutLayer` are macOS only |
| 6 | Several built-in panels at different modes | `changes` emits on every screen change. The geometry is computed from the mode each time, not cached |
| 7 | Corners | Done (#40, schema 0.5): `visibleOutline()` returns the visible area, the panel rectangle with its four corners rounded as the chosen profile's `panel.corners` state them, and a top-edge notch, or a hole on the top edge, cut out of its top edge. One clockwise loop; a hole inside the panel adds a counterclockwise one. Without a profile or without corners, and for the reported rectangle, the corners are square. A screen with no cut-out takes its corners from a published `none` profile for its key. Corner values are hand-fit: `trust` does not cover them. macOS adds `visiblePath()` |
| 8 | Narrowing the other public types | Not in 0.5.0: Mimeo builds on `NotchedCore` and `NotchedMac`. The per-module products stay, with no stability promise |
| 9 | Module name | `Notched`, in `Sources/Notched`. The command line's module is `NotchedCLI`, since a module `notched` would share a build folder with `Notched` on a case-insensitive disk; the executable is still `notched` |
| 10 | An outset that cannot be made | Empty geometry, never an error: the calls cannot fail |
| 11 | A hole | A published (or, with `allowSeed`, seed) profile of cut-out kind `hole` is the screen's shape whether or not macOS reports a notch rectangle: `cutout` is `hole`, and every call above works on it. A hole on the top edge (attachment `top-edge`) is merged into the top edge in `visibleOutline()` and gives `safeAreaTop` its bottom; a hole inside the panel is a second, counterclockwise loop, and `safeAreaTop` is 0. A notch profile is used only when macOS reports a notch. The hole seeds that NotchFit and Notched Measure's probe both write to the shared `.hole.json` file are never read, so on a Mac they do not change the shape. NotchFit cannot load a top-edge seed, and each app's save replaces the other's, keeping one previous copy. No published profile is a hole yet; the tests use the synthetic vectors |

## Migration

| Today | With ScreenShape |
|---|---|
| `Notch.builtIn(allowSeed: true)` → `Notch?` | `ScreenShape.builtIn` or `ScreenShape(for: screen)` |
| `notch.status`, `notch.source` | `shape.trust`, `shape.profileID` |
| `try notch.ring(6, 14)` (pixels) | `shape.notchRing(inner: 3, outer: 7)` (points) |
| `notch.screenRect(padding: 64)` | `shape.cutoutRect.insetBy(dx: -32, dy: 0)` |
| `coverageRaster(_:mode:)` | `shape.coverage(for:)` |
| Observe `NSApplication.didChangeScreenParametersNotification` and rebuild | `for await s in ScreenShape.changes` |

`Notch` stays through 0.x, deprecated with a pointer to `ScreenShape`, and is removed at 1.0.

## Call sites

**Third-party app**

```swift
import Notched
let shape = ScreenShape(for: window.screen!)
glow.layer?.mask = shape.cutoutLayer(outset: 6)
```

**Mimeo** (dependency, public)

```swift
let shape = ScreenShape.model("Mac17,2", mode: CGSize(width: 3024, height: 1964))!
let copy = shape.applied(to: capture)
```
