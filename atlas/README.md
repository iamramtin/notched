# NotchAtlas

NotchAtlas holds measured, versioned geometry for display cut-outs (the notch on recent MacBook displays), and the tools to make and use it. It defines the profile format, reduces measurements to a profile, derives coverage rasters, row spans, and SVG paths from any profile, and builds design geometry on it: offsets, rings, smooth unions, clearance, morphs, and fitted models.

macOS reports only a rectangle for the notch: its height and the menu bar space beside it. Screen capture never sees the notch either, so a screenshot shows content the panel hides. NotchAtlas replaces the rectangle with a measured outline, a stated error, and a status that says how far to trust it.

No measured profiles are published yet.

## Quick start

Requires Swift 6.0 or later (Xcode 16 on macOS). Run from the repository root:

```sh
cd atlas
swift build -c release
mkdir -p ~/.local/bin
ln -sf "$PWD/.build/release/notchatlas" "$PWD/.build/release/notchatlas-mcp" ~/.local/bin/
notchatlas identify
notchatlas show vectors/profile-synthetic-seed.json
```

The other docs call the tools by name, so this assumes `~/.local/bin` is on `PATH`. `identify` lists each display and the notch macOS reports; `show` summarises a profile:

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

| Command | Does |
| --- | --- |
| `identify [--profiles DIR]` | Lists the displays (model, native panel size, vendor, product, and the notch macOS reports) and the matching profiles in `DIR`; macOS only |
| `show PROFILE` | Summarises a profile |
| `validate PROFILE...` | Checks profiles against the schema and the semantic rules, the digest included |
| `reduce EVIDENCE...` | Reduces observer trial logs (`.jsonl`), or a camera session file, to a profile, and reports its checks |
| `export PROFILE --format coverage\|rows\|svg\|svg-path\|points` | Derives geometry, optionally offset, with a derivation record naming the profile's digest |
| `design PROFILE` | Segments, offsets by both methods, a ring, a smooth union, free rectangles, and fits, with an optional SVG preview |
| `transform --from SPACE --to SPACE X,Y...` | Moves points between panel pixels, framebuffer pixels, display points, and AppKit global points |
| `validate-shape PROFILE --path D` | Measures how far a drawn shape (SVG path data or file) departs from the outline |

Every command takes `--json` and then prints one JSON object. Failures print `{"ok": false, "error": CODE, "message": TEXT}`. Exit status: 0 ok, 1 failed, 2 usage. No command needs Screen Recording permission.

## Modules

| Module | Platforms | Purpose |
| --- | --- | --- |
| `NotchAtlasCore` | macOS, Linux | Profiles, canonical serialisation, transforms, derived geometry, measurement and reduction |
| `NotchAtlasDesign` | macOS, Linux | Design geometry over a contour: offsets, rings, smooth unions, clearance, morphs, fits, SVG |
| `NotchAtlasMac` | macOS | Display identification and evidence images |
| `NotchAtlasSwiftUI` | macOS | SwiftUI adapters |
| `NotchAtlasAppKit` | macOS | `CGPath` and `CAShapeLayer` adapters |
| `NotchAtlasTools` | macOS, Linux | The operations the command line and the MCP server share |
| `notchatlas` | macOS, Linux | The command-line tool |
| `notchatlas-mcp` | macOS, Linux | The geometry MCP server, over standard input and output |

On Linux, the package contains only the portable modules, the command-line tool, and the MCP server.

`apps/Measure` is NotchAtlas Measure, a macOS 15 app that runs the observer method on the built-in display: the probe for a seed, the sessions, and the report. See `docs/measuring.md`. The only dependency is `swift-argument-parser`, used by the command-line tool.

## How it works

- **Definition.** A profile is the orthographic occlusion in panel pixels, as a closed contour with per-vertex sigma. See `docs/definition.md`.
- **Observer method.** A person at the Mac measures the cut-out on the panel with two tasks, vernier alignment and occlusion matching, about 35 judgements per point, each adaptive. Calibration against on-screen shapes of known geometry measures and removes the observer's own bias. No camera is needed. See `docs/definition.md`.
- **Edge integration.** Fiducials on three or more sides of the region fix a homography from panel to photo. Along the contour's normal at every 0.2 px, the photo's normalised brightness is integrated across the edge, which places the edge to a fraction of a pixel under any symmetric blur.
- **Occlusion photometry.** The panel lights a sparse grid of single pixels at each of 16 phases. Each pixel's light, against reference pixels far from the edge, gives its coverage directly. Colour channels are measured separately and averaged, so each subpixel counts equally.
- **Parallax.** The edge's depth above the pixels is solved from several viewing angles and corrected for.
- **Determinism.** The same evidence and tool version give byte-identical profiles.

## More

- [`docs/definition.md`](docs/definition.md): coordinates, parallax, status, error figures, canonical form.
- [`docs/contributing-profiles.md`](docs/contributing-profiles.md): making and submitting a profile.
- [`docs/measuring.md`](docs/measuring.md): running an observer session, and what its profiles claim.
- [`docs/design.md`](docs/design.md): design geometry, its two offset methods, and the adapters.
- [`docs/agents.md`](docs/agents.md): the command line's JSON and the MCP server, with client configuration.
- [`docs/signing.md`](docs/signing.md): the signing identity the Measure app needs.
- [`docs/manual-checklist.md`](docs/manual-checklist.md): the test suite and checks on hardware.
- [`schema/profile.schema.json`](schema/profile.schema.json): the profile schema (JSON Schema 2020-12).
- [`vectors/`](vectors/): cases for other implementations.

Tests: `swift test -c release`.

Code is under Apache-2.0 (`LICENSE`). Profiles and test vectors are under CC0-1.0 (`LICENSE-DATA`).
