# NotchAtlas

NotchAtlas holds measured, versioned geometry for display cut-outs (the notch on recent MacBook displays), and the tools to make and use it. It defines the profile format, reduces photographs of a target on the panel to a profile, and derives coverage rasters, row spans, and SVG paths from any profile.

macOS reports only a rectangle for the notch: its height and the menu bar space beside it. Screen capture never sees the notch either, so a screenshot shows content the panel hides. NotchAtlas replaces the rectangle with a measured outline, a stated error, and a status that says how far to trust it.

No measured profiles are published yet.

## Quick start

Requires Swift 6.0 or later.

```sh
cd atlas
swift build -c release
.build/release/notchatlas identify
.build/release/notchatlas show vectors/profile-synthetic-seed.json
```

```
synthetic-seed  sha256:04e8fa5e7af80b476d3f0275d5a1e8f58d1838d5c6df18a8c53a296a033a6d4f
status: seed (not authoritative: never presented as the real outline)
key: Test1,1, panel 3024×1964, vendor 1552, product 41227
contour: 3480 vertices, area 23381.082 px²
error (95th percentile): straight not measured, corner not measured, coverage RMS not measured
parallax: not measured
measurements: row-mask 0.0.0 2026-11-03 by test
```

| Command | Does |
| --- | --- |
| `identify` | Lists the displays (model, native panel size, vendor, product, and the notch macOS reports) and any matching profile; macOS only |
| `show PROFILE` | Summarises a profile |
| `validate PROFILE...` | Checks profiles against the schema and the semantic rules, the digest included |
| `reduce SESSION` | Reduces a measurement session to a profile with status `measured` |
| `export PROFILE --format coverage\|rows\|svg` | Derives geometry, with a derivation record naming the profile's digest |

Every command takes `--json` and then prints one JSON object. Failures print `{"ok": false, "error": CODE, "message": TEXT}`. Exit status: 0 ok, 1 failed, 2 usage. No command needs Screen Recording permission.

## Modules

| Module | Platforms | Purpose |
| --- | --- | --- |
| `NotchAtlasCore` | macOS, Linux | Profiles, canonical serialisation, transforms, derived geometry, measurement and reduction |
| `NotchAtlasDesign` | macOS, Linux | Design geometry over a contour |
| `NotchAtlasMac` | macOS | Display identification and evidence images |
| `NotchAtlasSwiftUI` | macOS | SwiftUI adapters |
| `NotchAtlasAppKit` | macOS | `CGPath` and `CAShapeLayer` adapters |
| `notchatlas` | macOS, Linux | The command-line tool |

On Linux, the package contains only the portable modules and the command-line tool. The only dependency is `swift-argument-parser`, used by the command-line tool.

## How it works

- **Definition.** A profile is the orthographic occlusion in panel pixels, as a closed contour with per-vertex sigma. See `docs/definition.md`.
- **Edge integration.** Fiducials on three or more sides of the region fix a homography from panel to photo. Along the contour's normal at every 0.2 px, the photo's normalised brightness is integrated across the edge, which places the edge to a fraction of a pixel under any symmetric blur.
- **Occlusion photometry.** The panel lights a sparse grid of single pixels at each of 16 phases. Each pixel's light, against reference pixels far from the edge, gives its coverage directly. Colour channels are measured separately and averaged, so each subpixel counts equally.
- **Parallax.** The edge's depth above the pixels is solved from several viewing angles and corrected for.
- **Determinism.** The same evidence and tool version give byte-identical profiles.

## More

- `docs/definition.md`: coordinates, parallax, status, error figures, canonical form.
- `docs/contributing-profiles.md`: making and submitting a profile.
- `docs/manual-checklist.md`: the test suite and checks on hardware.
- `schema/profile.schema.json`: the profile schema (JSON Schema 2020-12).
- `vectors/`: cases for other implementations.

Tests: `swift test -c release`.

Code is under Apache-2.0 (`LICENSE`). Profiles and test vectors are under CC0-1.0 (`LICENSE-DATA`).
