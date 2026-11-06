<p align="center"><img src="docs/notched.svg" width="112" alt="Notched icon: a display's notch traced by its measured outline"></p>

# Notched

Notched measures the notch on MacBook displays, the camera housing cut into the top of the screen, and turns each measurement into the notch's real outline, with a stated error and a status that says how far to trust it. It includes a measuring app that needs no camera, a versioned profile format, Swift libraries for masking the notch and designing around it, a command line, and an MCP server.

macOS describes the notch only as a rectangle. On a 3024 × 1964 MacBook Pro panel, it reports a box of 185 × 32 points, but the real cut-out has rounded corners and partly covers the pixels along its edge. Screen capture never sees it at all, so a screenshot shows content the panel itself hides. Notched replaces the rectangle with a measured outline, and every profile states its error and how far to trust it.

## Quick start

Requires Swift 6.0 or later (Xcode 16 or its Command Line Tools). The libraries and command line run on macOS 13 or later, Notched Measure on macOS 15, and the portable libraries and tools also build on Linux.

```sh
git clone https://github.com/iamramtin/notched && cd notched
swift build -c release
.build/release/notched identify
```

```
Built-in Retina Display (1, main): Mac17,2, panel 3024×1964, vendor 1552, product 41052, mode 3024×1964, reported notch 185.0×32.0 pt at (665.0, 0.0)
```

`identify` lists each display and the rectangle macOS reports. `show` summarises a profile, here the synthetic one the tests use:

```sh
.build/release/notched show vectors/profile-synthetic-seed.json
```

```
synthetic-seed  sha256:887d6da1d358827f514823ee900e946fdddfd168569eeb1468e2d7fd98dba966
status: seed (not authoritative: never presented as the real outline)
key: Test1,1, panel 3024×1964, vendor 1552, product 41227
contour: 3480 vertices, area 23381.082 px²
error (95th percentile): straight not measured, corner not measured, coverage RMS not measured
parallax: not measured
alignment: none
Instrument verification: none
measurements: row-mask 0.0.0 2026-11-03 by test
```

## Use it from Swift

```swift
.package(url: "https://github.com/iamramtin/notched", from: "0.1.0")
```

```swift
import Foundation
import NotchedCore

let bytes = try Data(contentsOf: URL(fileURLWithPath: "Mac17,2-3024x1964.json"))
guard let profile = try validateProfile(bytes: [UInt8](bytes)).profile else { fatalError("not a valid profile") }
print(profile.status)               // seed, measured, …
print(try svgPath(profile).pathData) // the outline as SVG path data, in panel pixels
```

`coverageRaster(_:mode:)` gives each pixel's covered fraction for a display mode, which is what masking a screenshot needs. `NotchedDesign` adds offsets, rings, smooth unions, and clearance for drawing around the notch, and `NotchedSwiftUI` and `NotchedAppKit` draw that geometry as a SwiftUI `Shape` or a `CGPath`.

## Measure a Mac

Notched Measure runs on the Mac being measured and needs no camera. A probe of single lit pixels finds the edge roughly, then an observer session of about 90 minutes pins it down: the observer judges alignments and matches on the panel itself, and calibration against shapes of known geometry removes the observer's own bias. The report exports a `measured` profile with its 95% bounds. See [`docs/measuring.md`](docs/measuring.md).

## How far to trust a profile

| Status | Means | Presented as the real outline |
| --- | --- | --- |
| `reported` | Only the rectangle macOS reports | No |
| `seed` | A starting point, such as a probe | No |
| `measured` | One session of a measurement method, with its error | Yes |
| `corroborated` | Two independent sessions or methods that agree | Yes |
| `validated` | Corroborated, and the method checked against a shape of known geometry | Yes |

Every API and tool result that comes from a profile carries its status, and a `seed` stays a seed through every operation. No measured profiles are published yet; [`docs/contributing-profiles.md`](docs/contributing-profiles.md) covers adding one.

## What's included

| Part | Platforms | Purpose |
| --- | --- | --- |
| `NotchedCore` | macOS, Linux | Profiles, canonical JSON and SHA-256 digests, coordinate transforms, coverage, and reduction |
| `NotchedDesign` | macOS, Linux | Offsets, rings, smooth unions, clearance, morphs, and fits |
| `NotchedProfiles` | macOS, Linux | The published profiles, as `BundledProfiles` |
| `NotchedMac` | macOS | Display identification, and `Notch`: the built-in display's outline in one call |
| `NotchedSwiftUI`, `NotchedAppKit` | macOS | `Shape`, `CGPath`, and `CAShapeLayer` adapters |
| `notched` | macOS, Linux | The command line: `identify` (macOS only), `show`, `validate`, `reduce`, `export`, `design`, `transform`, and `validate-shape` |
| `notched-mcp` | macOS, Linux | The same operations as an MCP server over standard input and output |
| Notched Measure | macOS 15 | The measuring app, in `apps/Measure` |

Every command takes `--json`, and no command needs Screen Recording permission. The JSON and MCP interfaces are in [`docs/agents.md`](docs/agents.md).

## FAQ

**What size is the MacBook notch?** macOS describes the notch through `NSScreen` as a safe-area height and the two menu bar areas beside it, which gives a rectangle of 185 × 32 points on a 3024 × 1964 panel. The real outline is smaller at the corners, and only a measured profile gives it in pixels with an error.

**Does measuring need a camera or special equipment?** No. Notched Measure uses the panel and the observer's eye: people can see two edges misaligned by far less than a pixel, and the app calibrates for each observer.

**Why not use the rectangle macOS reports?** A mask drawn from the rectangle blacks out pixels that are visible on the panel and misses the corners' shape, which shows in screenshots, recordings, and designs placed close to the notch.

## Related

[Mimeo](https://github.com/iamramtin/mimeo) is a macOS screenshot and screen recording app that uses Notched profiles to save a copy of each capture with the notch drawn in.

## More

- [`docs/definition.md`](docs/definition.md): what a profile measures, its coordinates, and its error figures.
- [`docs/measuring.md`](docs/measuring.md): running a session, and what its profile claims.
- [`docs/design.md`](docs/design.md): design geometry and its adapters.
- [`docs/agents.md`](docs/agents.md): the command line's JSON and the MCP server.
- [`schema/profile.schema.json`](schema/profile.schema.json): the profile schema (JSON Schema 2020-12).
- [`CONTRIBUTING.md`](CONTRIBUTING.md): building, signing Notched Measure, tests, and checks on hardware.

Code is under Apache-2.0 ([`LICENSE`](LICENSE)). Profiles and test vectors are under CC0-1.0 ([`LICENSE-DATA`](LICENSE-DATA)).
