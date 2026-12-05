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

Five steps take a new user from nothing to a check of their own Mac's notch, and [Where next](#where-next) lists the rest of the docs. Each step keeps to the essentials and links the page that has the rest.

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

To run `notched` from any folder, link both programs into `~/.local/bin` and make sure that folder is on the `PATH`:

```sh
mkdir -p ~/.local/bin
ls -l ~/.local/bin
```

`ls -l` lists what the folder holds already, and prints nothing for an empty folder. `ln -s` never replaces a link, so it stops with `File exists` for a name that is taken. If that happens, `ls -l` shows where the old link points, and the old link can be removed before linking again. Then link, and check whether `~/.local/bin` is already on the `PATH`:

```sh
ln -s "$PWD/.build/release/notched" "$PWD/.build/release/notched-mcp" ~/.local/bin/
echo "$PATH" | tr ':' '\n' | grep -Fx "$HOME/.local/bin"
```

The second command prints the folder when it is on the `PATH` and nothing when it is not. If it prints the folder, skip the next block. Otherwise append the folder to the `PATH` in `~/.zshrc` (zsh is the macOS default shell). Bash users append to `~/.bash_profile` instead. When `~/.zshrc` is a symlink, for example into a dotfiles repository, the append and the removal below act on the link's target file, and the link stays. The comment at the end of the line marks it as the install's, for the removal below. The leading newline in `printf` keeps the line apart from a last line that has no newline of its own:

```sh
printf '\n%s\n' 'export PATH="$HOME/.local/bin:$PATH" # added for notched' >> ~/.zshrc
```

A new terminal reads the file, so open one and check:

```sh
notched --version
```

```
0.4.0
```

The programs read the published profiles from `Notched_NotchedProfiles.bundle`, which sits beside the real file in `.build/release`. A link finds it there. A copied `notched` without the bundle finds no published profile: `identify` lists none, `compare` reports a profile id as not found, and `coverage` with `--markdown` or `--json` (bare `coverage` asks for one of them first) stops with `the published model catalogue is not found; pass --catalogue FILE`. Commands given a file path, such as `notched validate vectors/profile-synthetic-seed.json`, still work. Copy the bundle beside a copied `notched` to restore the profiles. A link breaks when the clone moves or `.build` is removed.

To remove the install, run this from the clone to delete the two links and the line the install added to `~/.zshrc` (`~/.bash_profile` for bash):

```sh
for n in notched notched-mcp; do case "$(readlink "$HOME/.local/bin/$n")" in "$PWD/.build/release/"*) rm "$HOME/.local/bin/$n";; esac; done
tmp=$(mktemp) && sed '/# added for notched$/d' ~/.zshrc > "$tmp" && cat "$tmp" > ~/.zshrc; rm -f "$tmp"
```

The loop removes a name only when it is a link into this clone's `.build/release`. A different `notched` in `~/.local/bin`, whether a file or a link elsewhere, stays. The `sed` line writes to a temporary file and `cat` copies it back, which keeps `~/.zshrc` the same file (or link) and leaves the temporary file to `rm`. It deletes only lines that end in `# added for notched`, so an identical `export PATH` line that was there before stays, and nothing is deleted when the append was skipped. When the file already ended with a newline, the blank line the append added stays too. `~/.local/bin` stays, and `rmdir ~/.local/bin` removes it when it is empty.

**Release archive.** A release also has `notched-0.4.0-macos-arm64.tar.gz` for Apple silicon, with a `SHA256SUMS` file. The programs in it are not notarised, so macOS can refuse to open them after a download. Check the download and unpack it. Removing the quarantine mark from the unpacked folder is the user's own decision:

```sh
shasum -a 256 -c SHA256SUMS
tar xzf notched-0.4.0-macos-arm64.tar.gz
xattr -dr com.apple.quarantine notched-0.4.0
```

Then link `notched` and `notched-mcp` from `notched-0.4.0/` as above. The folder keeps the profiles bundle beside them.

### This machine

```sh
notched identify
```

```
Built-in Retina Display (1, main): Mac15,13, panel 2880×1864, vendor 1552, product 41045, mode 2880×1864, reported rectangle 156.0×28.0 pt at (642.0, 0.0)
```

Under the display line, `identify` lists each published profile for the Mac, for example `  profile Mac17,2-3024x1964-hand-fit-2026-11-07: seed (not authoritative)`. The Mac in these examples (a Mac15,13) prints only the display line, which means no published profile matches it.

A Mac with no notch lists its display without a reported rectangle: [`docs/checking.md`](docs/checking.md#on-a-mac-with-no-notch) shows what each tool prints there.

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

Panel pixels are the display's own pixels. A point is macOS's layout unit, two panel pixels at the default size on the Mac in these examples, so `identify`'s 156.0×28.0 pt is `report`'s 312×56 panel px.

`notched help` lists every command, and `notched help report` shows one command's options:

```sh
notched help
```

```
OVERVIEW: Measured display cut-out geometry: profiles, validation, reduction,
and export; and what macOS reports.

USAGE: notched <subcommand>

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.

SUBCOMMANDS:
  identify                List the displays: model, panel, vendor, product, the
                          notch macOS reports, and any matching profile.
  show                    Summarise a profile: key, status, errors, and shape.
  validate                Check profiles, reported-geometry records, and model
                          catalogues against their schemas and the semantic
                          rules, the digest included.
  target                  Draw the frames a camera session photographs, as PNG
                          files.
  reduce                  Reduce evidence to a profile: observer trial logs
                          (.jsonl), or a camera session file.
  export                  Derive geometry from a profile: a coverage raster for
                          a display mode (JSON or a greyscale PNG), row spans,
                          or the outline (optionally offset) as SVG, SVG path
                          data, or points.
  release-assets          Write the release files of every published profile,
                          or check a written set.
  design                  Design geometry from a profile: segments, offsets by
                          both methods, a ring, a smooth union, clearance, and
                          fits.
  transform               Move points between panel-px, framebuffer-px,
                          display-pt, and global-pt by a display's geometry.
  validate-shape          Compare a drawn shape (SVG path data, an SVG file, or
                          a picture of it) with a profile's outline, within a
                          tolerance.
  report                  Print what macOS reports about the built-in display
                          in its current mode, as a reported-geometry record.
  compare                 Print a profile's bounding box against the cut-out
                          rectangle macOS reports, per edge.
  coverage                Print which catalogued Mac models have profiles and
                          records (not a coverage raster: see export --format
                          coverage).

  See 'notched help <subcommand>' for detailed help.
```

`notched validate` checks a profile file:

```sh
notched validate vectors/profile-synthetic-seed.json
```

```
vectors/profile-synthetic-seed.json: valid, status seed
```

### This notch against its profile

`notched identify` lists under a display each published profile for it, most trusted first. A Mac with none, like the Mac in these examples, can make a first seed with NotchFit: [`docs/checking.md`](docs/checking.md#on-a-mac-with-no-profile-yet) walks through it and saves the seed to the real seeds folder. On a Mac with a published profile, `notched compare` sets that profile's box against the rectangle this Mac reports, edge by edge, in panel pixels:

`notched compare` takes a profile id or a profile file path ([which commands take which](docs/agents.md#profile-id-or-file-path)). The usage is `notched compare PROFILE_ID`, where `PROFILE_ID` is a placeholder for an id that `identify` lists under the display, never a literal id. The published profile, a hand-fit seed for a Mac17,2, has a real id. The Mac in these examples (a Mac15,13) has no profile listed, and the profile of another panel is refused:

```sh
notched compare Mac17,2-3024x1964-hand-fit-2026-11-07
```

```
notched: profile Mac17,2-3024x1964-hand-fit-2026-11-07 is for model Mac17,2, panel 3024×1964, vendor 1552, product 41052; record reported-Mac15,13-2880x1864-25F84-2880x1864-1440x932-60hz is for model Mac15,13, panel 2880×1864, vendor 1552, product 41045
```

The command exits with status 2 in that case. An id that matches no published profile and no file exits with status 1:

```sh
notched compare no-such-profile
```

```
notched: no profile file or id no-such-profile among the published profiles or in no directories
```

With a matching profile it prints the difference per edge, profile minus record, and exits 0 whatever the figures are. [`docs/recipes.md`](docs/recipes.md#how-does-a-profile-compare-with-what-macos-reports) shows the output with a synthetic pair, where every difference is +0.000. A real pair does not give zeros: macOS reports a rectangle in points, a hand fit is set by eye in whole panel pixels, and the rectangle has square corners where the housing's are rounded, so the profile's edges are not expected to equal the rectangle's, and the figures are never a pass mark. [`docs/checking.md`](docs/checking.md#this-notch-against-its-profile) reads each figure.

### See the outline on screen

NotchFit draws a dotted outline over the notch, and NotchHalo draws a ring round it. NotchFit needs the notch's display at its default size ([display conditions](docs/checking.md#display-conditions)). NotchFit is signed with a certificate made once: [`docs/checking.md`](docs/checking.md#one-time-setup) walks through creating it, and then the build is:

```sh
(cd apps/NotchFit && NOTCHED_SIGN_IDENTITY="Notched Development" sh scripts/build-app.sh)
```

`Notched Development` is the certificate's name from that walkthrough. Use the name of the certificate that was made when it differs.

The build script refuses to run without the identity, and this step stops there on a Mac without the certificate. With the signed NotchFit built, open it with seeds going to a temporary folder:

```sh
SEEDS=$(mktemp -d)
open apps/NotchFit/build/NotchFit.app --args --seeds "$SEEDS"
```

`--seeds` points NotchFit at a temporary folder, so NotchFit saves nothing to the real seeds folder, `~/Library/Application Support/Notched Measure/seeds`. NotchHalo also reads that folder, and a newer seed there can win over the one in `$SEEDS` ([`docs/checking.md`](docs/checking.md#see-the-outline)). Press ← until the dots meet the housing, then Return to step through the stages ([Box, Corners, Shoulders, and Review](docs/measuring.md#the-seed)) and save. NotchHalo then draws the ring from that seed:

```sh
swift run -c release --package-path Examples NotchHalo --profiles "$SEEDS" --allow-seed
```

![Simulated: the lower left corner of NotchFit's dotted outline at 8 times its size against a fixed black housing. One pixel too big leaves grey between the dots and the housing, snug has the dots touching it, and one pixel too small hides the dots along the side while the bottom row, at the same depth, still shows.](docs/images/notchfit-dots.png)

The picture is simulated, not a photograph.

A good fit has dots touching the housing all the way round, no dot vanishing, and an even gap between the ring and the housing. A dot that is hidden means the outline is too small there, and a visible gap means it is too big. [`docs/checking.md`](docs/checking.md#see-the-outline) lists each misfit.

### Measure it properly

A hand fit gives a `seed`. A measured profile comes from Notched Measure: one session of about 90 minutes in a dark room, under the [display conditions](docs/checking.md#display-conditions). A session exports no higher than `seed` until one close-up photo of the panel's subpixels has verified the layout. The app is signed like NotchFit, with the same certificate:

```sh
(cd apps/Measure && NOTCHED_SIGN_IDENTITY="Notched Development" sh scripts/build-app.sh)
open "apps/Measure/build/Notched Measure.app"
```

[`docs/measuring.md`](docs/measuring.md) covers the session, which keeps its files, the seeds included, in `~/Library/Application Support/Notched Measure`.

## Where next

- [`docs/checking.md`](docs/checking.md): check a profile on this Mac, from the certificate to the ring.
- [`docs/measuring.md`](docs/measuring.md): running a session, and what its profile claims.
- [`docs/recipes.md`](docs/recipes.md): the command line, one question at a time.
- [`docs/design.md`](docs/design.md): `Notch`, design geometry, and its adapters.
- [`docs/agents.md`](docs/agents.md): the command line's JSON, [which commands take a profile id and which a file path](docs/agents.md#profile-id-or-file-path), and the MCP server.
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

Adding the package also resolves `swift-argument-parser`, which only the `notched` command uses: SwiftPM resolves every dependency a package's manifest declares, whichever products a caller uses, and splitting the command line into a package of its own, or manifest traits (Swift 6.1 and later, above the 6.0 floor), would be needed to avoid it. The library targets do not link it, so it adds no code to a caller's build.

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

Both are signed locally, as [`docs/checking.md`](docs/checking.md#one-time-setup) shows. [`docs/checking.md`](docs/checking.md#on-a-mac-with-no-profile-yet) walks through a hand fit to a drawn ring and saves the seed to the real seeds folder, and [`docs/measuring.md`](docs/measuring.md) covers the details.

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
| `notched` | macOS, Linux | The command line: `identify` (macOS only), `show`, `validate`, `target` (draws the frames a camera session photographs), `reduce`, `export`, `release-assets` (the files of a release of the published profiles, and a check of a written set), `design`, `transform`, `validate-shape`, `report` (macOS only), `compare`, and `coverage` (needs `--markdown` or `--json`; which catalogued models have profiles and records; the pixel raster is `export --format coverage`, and `--format coverage-png` writes it as a greyscale picture) |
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
