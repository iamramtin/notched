# ScreenShape: Notched's one-call surface (proposal, nothing built)

Target: Notched 0.5.0, stable at 1.0. Sources: brief 2.10, `notched.md` §4, HANDOFF §8.

## Goal

| | Today (0.4) | Target |
|---|---|---|
| Steps for an app | 10: package line, two products, 2 or 3 imports, main-actor call, an unexplained `nil`, read `status` and `source`, convert panel pixels with 3 calls, watch for screen changes | 1 package line, 1 product, 1 call |
| Result on a Mac without a profile | `nil` or a rectangle in pixels | A shape in points, labelled `systemReported` |
| Screens | built-in only | any `NSScreen` |
| Changes | none | `AsyncStream` |

## Sketch

```swift
.product(name: "Notched", package: "notched")   // umbrella: re-exports what ScreenShape needs

public struct ScreenShape: Sendable, Equatable {
  public init(for screen: NSScreen, allowSeed: Bool = true)
  public static var builtIn: ScreenShape? { get }               // nil only when there is no built-in display
  public static func model(_ id: String, mode: CGSize? = nil) -> ScreenShape?   // CI, tests, Linux

  public enum Cutout: Sendable { case none, notch, hole }
  public enum Trust: Sendable, Comparable { case systemReported, seed, measured(errorPixels: Double) }
  public let cutout: Cutout
  public let trust: Trust
  public let profileID: String?
  public let profileDigest: String?          // proposed answer to open question 3

  // geometry in points, local to the screen's top-left; empty when cutout == .none
  public func notchPath(outset: CGFloat = 0) -> CGPath
  public func notchRing(inner: CGFloat, outer: CGFloat) -> CGPath
  public func notchLayer(outset: CGFloat = 0) -> CAShapeLayer
  public var notchRect: CGRect { get }        // AppKit global coordinates, for a window frame
  public func visibleOutline() -> CGPath      // edges + corners + cut-out; schema 0.5

  // screenshots, in pixels
  public func coverage(for pixelSize: CGSize) -> CGImage   // 8-bit alpha, 255 = hidden
  public func applied(to screenshot: CGImage) -> CGImage

  public static var changes: AsyncStream<ScreenShape> { get }
}
extension ScreenShape { public var swiftUIShape: some Shape { get } }
```

## Rules

- Never returns `nil` for a real screen. The floor is the rectangle macOS reports, with `trust: .systemReported`.
- `trust` comes with every value, so a seed can never be shown as a measurement.
- Points out, pixels only for screenshot calls. No typed pixel spaces in the surface.
- No `NotchedError` in signatures. The call cannot fail. `model(_:)` returns `nil` for an unknown identifier.
- Everything else (`Notch`, `DesignPath`, typed spaces, the fitting code) moves to `package` access or SPI, or stays under the per-module products, marked "advanced, may break".

## Open questions

| # | Question | Proposal |
|---|---|---|
| 1 | `model(_:)` lookup by model identifier alone. Today the profile key also needs the display vendor and product (`Profile.swift:34-47`) | Add a catalogue index from model to default panel. With several panels, take the best status and expose `mode:` |
| 2 | A Mac without a notch. A `none` cut-out profile is refused today | Return `cutout: .none` from the catalogue with no profile needed. Allow `none` profiles in schema 0.5 |
| 3 | Should `trust` carry the profile digest | Yes, as `profileDigest`, for reproducible screenshots |
| 4 | `@MainActor` | `init(for:)` reads `NSScreen`, so it is main-actor. `model(_:)` and the geometry functions are nonisolated |
| 5 | Linux | `model(_:)`, `coverage` and `applied` work on Linux. `init(for:)`, `changes` and `notchLayer` are macOS only |
| 6 | Several built-in panels at different modes | `changes` emits on every mode change. The geometry is recomputed, not cached by mode |

## Migration

| Today | With ScreenShape |
|---|---|
| `Notch.builtIn(allowSeed: true)` → `Notch?` | `ScreenShape.builtIn` or `ScreenShape(for: screen)` |
| `notch.status`, `notch.source` | `shape.trust`, `shape.profileID` |
| `try notch.ring(6, 14)` (pixels) | `shape.notchRing(inner: 3, outer: 7)` (points) |
| `notch.screenRect(padding: 64)` | `shape.notchRect.insetBy(dx: -32, dy: 0)` |
| `coverageRaster(_:mode:)` | `shape.coverage(for:)` |
| Observe `NSApplication.didChangeScreenParametersNotification` and rebuild | `for await s in ScreenShape.changes` |

`Notch` stays through 0.x with a deprecation pointing to `ScreenShape`, and is removed at 1.0.

## Call sites

**Third-party app**

```swift
import Notched
let shape = ScreenShape(for: window.screen!)
glow.layer?.mask = shape.notchLayer(outset: 6)
```

**Mimeo** (dependency, public)

```swift
let shape = ScreenShape.model("Mac17,2", mode: CGSize(width: 3024, height: 1964))!
let copy = shape.applied(to: capture)          // replaces the rebuilt lookup in NotchCopy
```

**Tosh** (internal, not for the repo text)

```swift
// replaces the pinned `notched` binary and the hand notch-width numbers
for await shape in ScreenShape.changes where shape.cutout == .notch {
  layout.notch = shape.notchRect            // card width and band position
  layout.hairlineMask = shape.notchPath()   // attached shoulders and the lock ring
}
```

Tosh draws only on the built-in display, so it uses `builtIn` and `changes`. It needs `visibleOutline()` (schema 0.5) for edge-attached surfaces.
