<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/notched-dark.svg">
    <img src="docs/brand/notched.svg" width="112" alt="Notched icon: a display's notch traced by its measured outline">
  </picture>
</p>

# Notched

Notched gives the real outline of a MacBook's notch in panel pixels, with a stated error and a status that says how far to trust it. It includes a measuring app that needs no camera session, a hand-fit tool, a versioned profile format, Swift libraries, a command line, and an MCP server.

macOS describes the notch only as a rectangle: 185 × 32 points on a 3024 × 1964 panel. The real cut-out has rounded corners and partly covers the pixels along its edge, and screen capture never sees it at all, so a screenshot shows content the panel hides.

## Why it exists

Notched exists because masking the notch needs a shape, and a guessed rectangle blacks out pixels the panel shows. Instead of a guess, a program uses an outline measured on the panel itself, and every result carries its error.

## Quick start

Requires Swift 6.0 or later (Xcode 16 or its Command Line Tools) and macOS 13. Notched Measure needs macOS 15. The portable parts also build on Linux.

```sh
git clone https://github.com/iamramtin/notched && cd notched
swift build -c release
.build/release/notched identify
```

```
Built-in Retina Display (1, main): Mac17,2, panel 3024×1964, vendor 1552, product 41052, mode 3024×1964, reported rectangle 185.0×32.0 pt at (665.0, 0.0)
```

Check a profile and see how far to trust it, with the synthetic profile in `vectors/`:

```sh
.build/release/notched validate vectors/profile-synthetic-seed.json
```

```
vectors/profile-synthetic-seed.json: valid, status seed
```

[`docs/recipes.md`](docs/recipes.md) covers the other commands, one question at a time.

## Use it from Swift

Add the package to a new project:

```text
// Package.swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "demo",
  platforms: [.macOS(.v13)],
  dependencies: [.package(url: "https://github.com/iamramtin/notched", from: "0.4.0")],
  targets: [
    .executableTarget(name: "demo", dependencies: [.product(name: "NotchedMac", package: "notched")])
  ]
)
```

```swift
// Sources/demo/main.swift
import NotchedMac

// nil when no built-in display with a notch is active
if let notch = Notch.builtIn(allowSeed: true) {
  print(notch.status)  // measured or better when one exists, else a seed, else reported
  print(notch.source)  // profile, or reportedGeometry when only macOS's rectangle is there
  let band = try notch.ring(6, 14)  // the band 6 to 14 px outside the outline
  print(band.bounds!)
  print(notch.screenRect(padding: 64))  // a window frame over the notch, in AppKit points
}
```

`swift run` on a MacBook Pro with a 3024 × 1964 panel and a hand-fit seed prints:

```
seed
profile
Rect<PanelPixels>(x: 1303.0, y: 0.0, width: 418.0, height: 78.0)
(626.5, 918.0, 259.0, 64.0)
```

`Notch` reads the published profiles and, optionally, a folder of others. Without `allowSeed`, a seed never gives the outline, so `status` is `reported`, `source` is `reportedGeometry`, and the outline is macOS's rectangle, reported geometry that no profile stands behind, until a measured profile exists. With it, a seed such as a NotchFit hand fit gives the outline, and `status` stays `seed` so nothing presents it as measured. [`Examples/`](Examples) has NotchHalo, a ring of light around the notch, and `mask-png`, which draws the notch into a screenshot.

## Who it's for

- **Apps around the notch.** `Notch.builtIn()` gives the outline, rings, offsets, and a window frame over the notch.
- **Screenshots and recordings.** `coverageRaster(_:mode:)` gives each pixel's covered fraction, so a copy shows what the panel shows.
- **Design and mock-ups.** `notched export` writes the outline and offsets as SVG, and `notched validate-shape` checks a drawn shape, or a picture of one (macOS), against a profile.
- **MCP clients.** `notched-mcp` offers seven of the operations (`list_displays`, `get_profile`, `get_coverage`, `export_path`, `transform`, `validate_shape`, `get_reported_geometry`) over standard input and output; [`docs/agents.md`](docs/agents.md) lists which commands have no tool.

## Make a profile

- **NotchFit** is a hand fit. It draws a dotted outline over the notch, set against the housing pixel by pixel. It saves a `seed`. It fits a notch hanging from the top edge, with the sides mirrored about the panel's centre or set apart, or a hole, a circle or a stadium, which is saved to its own file.

  ![NotchFit's dotted outline, too wide on the left and snug on the right, at 6 times its size](docs/images/notchfit-dots.png)

  ![NotchFit's HUD in the Box stage](docs/images/notchfit-hud.png)

- **Notched Measure** needs no camera session. A probe finds the edge roughly, then a session of about 90 minutes pins it down: the observer judges alignments on the panel itself, and calibration against shapes of known geometry removes the observer's own bias. It exports a `measured` profile with 95% bounds once one close-up photo of the panel's subpixels (a phone through a magnifier or macro lens) has verified the layout; its digest is recorded in the profile. Without the photo the session exports `seed` and names the cap.

Both are signed locally, as [`CONTRIBUTING.md`](CONTRIBUTING.md#signing-notchfit) shows. [`docs/demo.md`](docs/demo.md) walks through a hand fit to a drawn ring, and [`docs/measuring.md`](docs/measuring.md) covers the details.

## How far to trust a profile

| Status | Means | Presented as the real outline |
| --- | --- | --- |
| `reported` | Only the rectangle macOS reports, as the `Notch` fallback or in an older profile | No |
| `seed` | A starting point, such as a probe or a hand fit | No |
| `measured` | One session of a measurement method, with its error | Yes |
| `corroborated` | Two independent sessions or methods that agree | Yes |
| `validated` | Corroborated, and the method checked against a shape of known geometry | Yes |

Every result from a profile carries its status, and a `seed` stays a seed through every operation. `notched validate` refuses a status above `seed` unless a camera or observer method is among the measurements. No measured profiles are published yet; one hand-fit seed is, for a 14-inch MacBook Pro (M5). [`docs/contributing-profiles.md`](docs/contributing-profiles.md) covers adding one.

## What's included

| Part | Platforms | Purpose |
| --- | --- | --- |
| `NotchedCore` | macOS, Linux | Profiles, canonical JSON and SHA-256 digests, coordinate transforms, coverage, and reduction |
| `NotchedDesign` | macOS, Linux | Offsets, rings, smooth unions, clearance, morphs, and fits |
| `NotchedProfiles` | macOS, Linux | The published profiles, as `BundledProfiles`, and the model catalogue, as `BundledCatalogue` |
| `NotchFitCore` | macOS, Linux | The logic of a hand fit: parameters, pointer zones, dots, contour, and the seed profile |
| `NotchedMac` | macOS | Display identification, what macOS reports (`ReportedGeometry.builtIn()`), and `Notch` |
| `NotchedSwiftUI`, `NotchedAppKit` | macOS | `Shape`, `CGPath`, and `CAShapeLayer` adapters |
| `notched` | macOS, Linux | The command line: `identify` (macOS only), `show`, `validate`, `target` (draws the frames a camera session photographs), `reduce`, `export`, `release-assets` (the files of a release of the published profiles, and a check of a written set), `design`, `transform`, `validate-shape`, `report` (macOS only), `compare`, and `coverage` (which catalogued models have profiles and records; the pixel raster is `export --format coverage`, and `--format coverage-png` writes it as a greyscale picture) |
| `notched-mcp` | macOS, Linux | Seven of the operations as an MCP server |
| Notched Measure | macOS 15 | The measuring app and camera target viewer, in `apps/Measure` |
| NotchFit | macOS 13 | The hand-fit app, in `apps/NotchFit` |

Every command takes `--json`, and none needs Screen Recording permission.

## What it doesn't do

It doesn't capture the screen or ask for Screen Recording permission. It doesn't present a seed as the outline, and it doesn't fall back to the reported rectangle silently: `source` and `status` always say which one applies.

## FAQ

**Does measuring need a camera or special equipment?** No camera session. Notched Measure uses the panel and the observer's eye, which sees two edges misaligned by far less than a pixel. Reaching `measured` needs one close-up photo of the panel's subpixels (a phone through a magnifier or macro lens), whose digest the profile records. Without it the session exports `seed` and names the cap.

**Why not use the rectangle macOS reports?** A mask drawn from it blacks out pixels the panel shows and misses the corners' shape, which shows in screenshots, recordings, and designs close to the notch.

**What size is the MacBook notch?** macOS gives a safe-area height and the two menu bar areas beside the notch, a rectangle of 185 × 32 points on a 3024 × 1964 panel. Only a measured profile gives the real outline in pixels, with an error.

## More

- [`docs/definition.md`](docs/definition.md): what a profile measures, its coordinates, and its error figures.
- [`docs/measuring.md`](docs/measuring.md): running a session, and what its profile claims.
- [`docs/demo.md`](docs/demo.md): from a hand fit to a ring around the notch.
- [`docs/recipes.md`](docs/recipes.md): the command line, one question at a time.
- [`docs/design.md`](docs/design.md): `Notch`, design geometry, and its adapters.
- [`docs/coverage.md`](docs/coverage.md): which catalogued Mac models have profiles and records, from `notched coverage --markdown`.
- [`docs/agents.md`](docs/agents.md): the command line's JSON and the MCP server.
- [`docs/contributing-profiles.md`](docs/contributing-profiles.md): contributing a record or a profile, from one command to a camera session; [`docs/reviewing-profiles.md`](docs/reviewing-profiles.md) is what a reviewer checks.
- [`schema/profile.schema.json`](schema/profile.schema.json): the profile schema (JSON Schema 2020-12).
- [`schema/reported-geometry.schema.json`](schema/reported-geometry.schema.json): the schema of a record of what macOS reports, and [`records/`](records) for how a record is made.
- [`CONTRIBUTING.md`](CONTRIBUTING.md): building, signing, tests, and checks on hardware.
- [`SECURITY.md`](SECURITY.md): reporting a vulnerability.

Code is under Apache-2.0 ([`LICENSE`](LICENSE)). Profiles, records, the model catalogue, and test vectors are under CC0-1.0 ([`LICENSE-DATA`](LICENSE-DATA)). The model catalogue quotes short passages of Apple Support pages for citation; quoted text stays Apple's, and CC0-1.0 covers the rest.
