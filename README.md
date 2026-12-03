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

Six steps take a new user from nothing to a check of their own Mac's notch. Each step keeps to the essentials and links the page that has the rest.

### Install

Requires Swift 6.0 or later (Xcode 16 or its Command Line Tools) and macOS 13. Notched Measure needs macOS 15. The portable parts also build on Linux. The macOS builds are tested with Xcode 26.6 on macOS 26.5.

```sh
git clone https://github.com/iamramtin/notched && cd notched
swift build -c release
swift run -c release notched --version
```

```
0.4.0
```

The package has two products, `notched` and `notched-mcp`, so a plain `swift run` stops with `error: multiple executable products available: notched, notched-mcp`. Name the product, as above, or run the built file at `.build/release/notched`.

To run `notched` from any folder, link both programs into a folder on the `PATH` and add that folder to zsh's `PATH`:

```sh
mkdir -p ~/.local/bin
ln -sf "$PWD/.build/release/notched" "$PWD/.build/release/notched-mcp" ~/.local/bin/
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
notched --version
```

```
0.4.0
```

The programs read the published profiles from `Notched_NotchedProfiles.bundle`, which sits beside the real file in `.build/release`. A link finds it there. A copied `notched` needs the bundle copied beside it, or it stops with `the published model catalogue is not found; pass --catalogue FILE`. A link breaks when the clone moves or `.build` is removed.

To remove the install, delete the two links and the `export PATH` line from `~/.zshrc`:

```sh
rm ~/.local/bin/notched ~/.local/bin/notched-mcp
```

**Release archive.** A release also has `notched-0.4.0-macos-arm64.tar.gz` for Apple silicon, with a `SHA256SUMS` file. The programs in it are not notarised, so macOS can refuse to open them after a download. Check the download, unpack it, and, remove, at the user's own decision, the quarantine mark from the unpacked folder:

```sh
shasum -a 256 -c SHA256SUMS
tar xzf notched-0.4.0-macos-arm64.tar.gz
xattr -dr com.apple.quarantine notched-0.4.0
```

Then link `notched` and `notched-mcp` from `notched-0.4.0/` as above. The folder keeps the profiles bundle beside them.

### Your machine

```sh
notched identify
```

```
Built-in Retina Display (1, main): Mac15,13, panel 2880×1864, vendor 1552, product 41045, mode 2880×1864, reported rectangle 156.0×28.0 pt at (642.0, 0.0)
```

`notched report` prints what macOS reports about the built-in display in its current mode:

```sh
notched report
```

```
reported-Mac15,13-2880x1864-25F84-2880x1864-1440x932-60hz  sha256:e5fcafa13e8501908ad940dfe4bcffb9550b8599b5d7ba5b6a48c44dee5a41c2
key: Mac15,13, panel 2880×1864, vendor 1552, product 41045
os 26.5.2 (25F84)
mode: 2880×1864 px, 1440×932 pt, backing scale 2, native, 60 Hz
frame: 1440×932 pt
visible frame: 1440×903 pt at (0, 29)
safe area insets: top 28, left 0, bottom 0, right 0 pt
top left area: 642×28 pt at (0, 0)
top right area: 642×28 pt at (798, 0)
reported rectangle: 312×56 panel px at (1284, 0)
reported geometry: what macOS says, never the real outline
```

The output is the Mac's own, so it differs from one model to the next. The fields:

| Field | Means |
| --- | --- |
| Model | The Mac's model identifier, such as `Mac15,13`. |
| Panel | The display's native size in pixels. |
| Vendor, product | The display's vendor and product numbers, from macOS. |
| Mode | The framebuffer size the display runs in now. `native` means one screen pixel per panel pixel, the default size. |
| Reported rectangle | The notch as macOS describes it: a rectangle in points, here also in panel pixels. It is never the real outline. |

`notched help` lists every command, and `notched help report` shows one command's options.

### Your notch against its profile

`notched identify` lists under a display each published profile for it, most trusted first. On a Mac with a published profile, `notched compare` sets that profile's box against the rectangle this Mac reports, edge by edge, in panel pixels:

```sh
notched compare PROFILE_ID
```

`PROFILE_ID` is the id of a listed profile. This Mac, a Mac15,13, has none listed, and a profile of another panel is refused:

```sh
notched compare Mac17,2-3024x1964-hand-fit-2026-11-07
```

```
notched: profile Mac17,2-3024x1964-hand-fit-2026-11-07 is for model Mac17,2, panel 3024×1964, vendor 1552, product 41052; record reported-Mac15,13-2880x1864-25F84-2880x1864-1440x932-60hz is for model Mac15,13, panel 2880×1864, vendor 1552, product 41045
```

The command exits with status 2 in that case. With a matching profile it prints the difference per edge, profile minus record, and exits 0 whatever the figures are. [`docs/recipes.md`](docs/recipes.md#how-does-a-profile-compare-with-what-macos-reports) shows the output with a synthetic pair, where every difference is +0.000. A real pair does not give zeros: macOS reports a rectangle in points, a hand fit is set by eye in whole panel pixels, and the rectangle has square corners where the housing's are rounded, so the profile's edges are not expected to equal the rectangle's, and the figures are never a pass mark. [`docs/checking.md`](docs/checking.md#your-notch-against-its-profile) reads each figure. [`docs/checking.md`](docs/checking.md#on-a-mac-with-no-profile-yet) covers a Mac with no profile.

### See the outline on your screen

NotchFit draws a dotted outline over the notch, and NotchHalo draws a ring round it. Both need the notch's display at its default size. NotchFit is signed with a certificate made once, which [`docs/checking.md`](docs/checking.md#one-time-setup) walks through. With a built, signed NotchFit:

```sh
SEEDS=$(mktemp -d)
open apps/NotchFit/build/NotchFit.app --args --seeds "$SEEDS"
```

`--seeds` points NotchFit at a temporary folder, so no saved seed in the real folder is touched. Press ← until the dots meet the housing, then Return to step through the stages and save. NotchHalo then draws the ring from that seed:

```sh
swift run -c release --package-path Examples NotchHalo --profiles "$SEEDS" --allow-seed
```

![Simulated: the lower left corner of NotchFit's dotted outline at 8 times its size against a fixed black housing. One pixel too big leaves grey between the dots and the housing, snug has the dots touching it, and one pixel too small hides the dots.](docs/images/notchfit-dots.png)

The picture is simulated, not a photograph.

A good fit has dots touching the housing all the way round, no dot vanishing, and an even gap between the ring and the housing. A dot that is hidden means the outline is too small there, and a visible gap means it is too big. [`docs/checking.md`](docs/checking.md#see-the-outline) lists each misfit.

### Measure it properly

A hand fit gives a `seed`. A measured profile comes from Notched Measure: one session of about 90 minutes in a dark room, at the default display size, with True Tone and automatic brightness off. A session exports no higher than `seed` until one close-up photo of the panel's subpixels has verified the layout. [`docs/measuring.md`](docs/measuring.md) covers the session.

### Validate a profile

```sh
notched validate vectors/profile-synthetic-seed.json
```

```
vectors/profile-synthetic-seed.json: valid, status seed
```

## Where next

- [`docs/checking.md`](docs/checking.md): check a profile on this Mac, from the certificate to the ring.
- [`docs/measuring.md`](docs/measuring.md): running a session, and what its profile claims.
- [`docs/recipes.md`](docs/recipes.md): the command line, one question at a time.
- [`docs/design.md`](docs/design.md): `Notch`, design geometry, and its adapters.
- [`docs/agents.md`](docs/agents.md): the command line's JSON and the MCP server.
- [`docs/definition.md`](docs/definition.md): what a profile measures, its coordinates, and its error figures.
- [`docs/coverage.md`](docs/coverage.md): which catalogued Mac models have profiles and records.
- [`docs/contributing-profiles.md`](docs/contributing-profiles.md): contributing a record or a profile; [`docs/reviewing-profiles.md`](docs/reviewing-profiles.md) is what a reviewer checks.
- [`Examples/`](Examples): NotchHalo and `mask-png`.
- [`CONTRIBUTING.md`](CONTRIBUTING.md): building, tests, releasing, and checks on hardware.
- [`SECURITY.md`](SECURITY.md): reporting a vulnerability.
- [`schema/profile.schema.json`](schema/profile.schema.json) and [`schema/reported-geometry.schema.json`](schema/reported-geometry.schema.json): the schemas, with [`records/`](records) for how a record is made.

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

`swift run -c release demo` on a Mac with no profile, here a MacBook Air 15-inch (M3), prints:

```
reported
reportedGeometry
Rect<PanelPixels>(x: 1270.0, y: 0.0, width: 340.0, height: 70.0)
(610.0, 872.0, 220.0, 60.0)
```

On a MacBook Pro with a 3024 × 1964 panel and a hand-fit seed it prints:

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

  ![NotchFit's HUD card in the Box stage: width 368 px, edges 1328 and 1696, depth 64 px, and the keys that change them](docs/images/notchfit-hud.png)

- **Notched Measure** needs no camera session. A probe finds the edge roughly, then a session of about 90 minutes pins it down: the observer judges alignments on the panel itself, and calibration against shapes of known geometry removes the observer's own bias. It exports a `measured` profile with 95% bounds once one close-up photo of the panel's subpixels (a phone through a magnifier or macro lens) has verified the layout; its digest is recorded in the profile. Without the photo the session exports `seed` and names the cap.

Both are signed locally, as [`docs/checking.md`](docs/checking.md#one-time-setup) shows. [`docs/checking.md`](docs/checking.md#on-a-mac-with-no-profile-yet) walks through a hand fit to a drawn ring, and [`docs/measuring.md`](docs/measuring.md) covers the details.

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

Code is under Apache-2.0 ([`LICENSE`](LICENSE)). Profiles, records, the model catalogue, and test vectors are under CC0-1.0 ([`LICENSE-DATA`](LICENSE-DATA)). The model catalogue quotes short passages of Apple Support pages for citation; quoted text stays Apple's, and CC0-1.0 covers the rest.
