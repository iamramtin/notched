<p align="center"><img src="docs/notched.svg" width="112" alt="Notched icon: a display's notch traced by its measured outline"></p>

# Notched

Notched measures the notch on MacBook displays, the camera housing cut into the top of the screen, and turns each measurement into the notch's real outline, with a stated error and a status that says how far to trust it. It includes a measuring app that needs no camera, a versioned profile format, Swift libraries for masking the notch and designing around it, a command line, and an MCP server.

macOS describes the notch only as a rectangle. On a 3024 × 1964 MacBook Pro panel, it reports a box of 185 × 32 points, but the real cut-out has rounded corners and partly covers the pixels along its edge. Screen capture never sees it at all, so a screenshot shows content the panel itself hides. Notched replaces the rectangle with a measured outline, and every profile states its error and how far to trust it.

## Who it's for

- **Apps around the notch**: `Notch.builtIn()` gives the outline, rings, offsets, and a window frame over the notch.
- **Screenshots and recordings**: `coverageRaster(_:mode:)` gives each pixel's covered fraction, so a copy shows what the panel shows ([`Examples/mask-png`](Examples/mask-png)).
- **Design and mock-ups**: `notched export` writes the outline and offsets as SVG, and `notched validate-shape` checks a drawn shape against a profile.

## Quick start

Requires Swift 6.0 or later (Xcode 16 or its Command Line Tools) and macOS 13, or macOS 15 for Notched Measure. The portable parts also build on Linux.

```sh
git clone https://github.com/iamramtin/notched && cd notched
swift build -c release
.build/release/notched identify
```

```
Built-in Retina Display (1, main): Mac17,2, panel 3024×1964, vendor 1552, product 41052, mode 3024×1964, reported notch 185.0×32.0 pt at (665.0, 0.0)
```

[`docs/recipes.md`](docs/recipes.md) covers the other commands, one question at a time.

## Use it from Swift

```swift
.package(url: "https://github.com/iamramtin/notched", from: "0.1.0")
```

```swift
import NotchedMac
import NotchedSwiftUI
import SwiftUI

// nil when no built-in display with a notch is active
if let notch = Notch.builtIn() {
  print(notch.status)  // measured or better, or reported: the rectangle macOS gives
  let band = try notch.ring(6, 14)  // 6 to 14 px outside the outline
  let window = notch.screenRect(padding: 64)  // a window frame over the notch
  let halo = DesignShape(band, frame: notch.frame(padding: 64)).fill(.purple)  // fills that window
}
```

`Notch` reads the published profiles and, optionally, a folder of others; a seed gives the outline only when the caller passes `allowSeed: true`, and its status stays `seed`. Underneath, `NotchedCore` validates profiles and gives coverage, `NotchedDesign` adds offsets, unions, and clearance, and `NotchedSwiftUI` and `NotchedAppKit` draw them. [`Examples/`](Examples) has two short programs to copy from.

## Measure a Mac

Notched Measure runs on the Mac being measured and needs no camera. A probe of single lit pixels finds the edge roughly, then a session of about 90 minutes pins it down: the observer judges alignments on the panel itself, and calibration against shapes of known geometry removes their own bias. It exports a `measured` profile with its 95% bounds ([`docs/measuring.md`](docs/measuring.md)). NotchFit makes a quicker, rougher start: a dotted outline set by eye against the housing, pixel by pixel, saved as a seed.

## How far to trust a profile

| Status | Means | Presented as the real outline |
| --- | --- | --- |
| `reported` | Only the rectangle macOS reports | No |
| `seed` | A starting point, such as a probe or a hand fit | No |
| `measured` | One session of a measurement method, with its error | Yes |
| `corroborated` | Two independent sessions or methods that agree | Yes |
| `validated` | Corroborated, and the method checked against a shape of known geometry | Yes |

Every result from a profile carries its status, and a `seed` stays a seed through every operation. A hand fit, set by eye in NotchFit, is a `seed` with no measured error: `notched validate` refuses a higher status unless a camera or observer method is among its measurements. No measured profiles are published yet; one hand-fit seed is, for a 14-inch MacBook Pro (M5). [`docs/contributing-profiles.md`](docs/contributing-profiles.md) covers adding a profile.

## What's included

| Part | Platforms | Purpose |
| --- | --- | --- |
| `NotchedCore` | macOS, Linux | Profiles, canonical JSON and SHA-256 digests, coordinate transforms, coverage, and reduction |
| `NotchedDesign` | macOS, Linux | Offsets, rings, smooth unions, clearance, morphs, and fits |
| `NotchedProfiles` | macOS, Linux | The published profiles, as `BundledProfiles` |
| `NotchFitCore` | macOS, Linux | The logic of a hand fit: parameters, pointer zones, dots, contour, and the seed profile |
| `NotchedMac` | macOS | Display identification, and `Notch` |
| `NotchedSwiftUI`, `NotchedAppKit` | macOS | `Shape`, `CGPath`, and `CAShapeLayer` adapters |
| `notched` | macOS, Linux | The command line: `identify` (macOS only), `show`, `validate`, `reduce`, `export`, `design`, `transform`, and `validate-shape` |
| `notched-mcp` | macOS, Linux | The same operations as an MCP server over standard input and output |
| Notched Measure | macOS 15 | The measuring app, in `apps/Measure` |
| NotchFit | macOS 13 | A hand fit of the notch, saved as a seed for Notched Measure, in `apps/NotchFit` |

Every command takes `--json`; none needs Screen Recording permission. The JSON and MCP interfaces are in [`docs/agents.md`](docs/agents.md).

## FAQ

**What size is the MacBook notch?** macOS gives a safe-area height and the two menu bar areas beside the notch, a rectangle of 185 × 32 points on a 3024 × 1964 panel. The real outline is smaller at the corners, and only a measured profile gives it in pixels with an error.

**Does measuring need a camera or special equipment?** No: Notched Measure uses the panel and the observer's eye, which sees two edges misaligned by far less than a pixel.

**Why not use the rectangle macOS reports?** A mask drawn from it blacks out pixels the panel shows and misses the corners' shape, which shows in screenshots, recordings, and designs close to the notch.

## Related

[Mimeo](https://github.com/iamramtin/mimeo) is a macOS screenshot and screen recording app that uses Notched profiles to save a copy of each capture with the notch drawn in.

## More

- [`docs/definition.md`](docs/definition.md): what a profile measures, its coordinates, and its error figures.
- [`docs/measuring.md`](docs/measuring.md): running a session, and what its profile claims.
- [`docs/recipes.md`](docs/recipes.md): the command line, one question at a time.
- [`docs/design.md`](docs/design.md): `Notch`, design geometry, and its adapters.
- [`docs/agents.md`](docs/agents.md): the command line's JSON and the MCP server.
- [`schema/profile.schema.json`](schema/profile.schema.json): the profile schema (JSON Schema 2020-12).
- [`CONTRIBUTING.md`](CONTRIBUTING.md): building, signing Notched Measure and NotchFit, tests, and checks on hardware.

Code is under Apache-2.0 ([`LICENSE`](LICENSE)). Profiles and test vectors are under CC0-1.0 ([`LICENSE-DATA`](LICENSE-DATA)).
