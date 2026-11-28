# Test vectors

Language-neutral cases for checking an implementation of the profile format, released under CC0-1.0 (see `../LICENSE-DATA`). The rules they test are in `../docs/definition.md`.

| File | Cases |
| --- | --- |
| `canonical-json.json` | JSON text with no schema, its compact canonical form, and that form's SHA-256 |
| `canonical-numbers.json` | A number's text in a profile field of a given schema type, and its canonical text: ties, binary64 products, and integers in decimal fields |
| `rasterize.json` | Polygons and the exact area coverage of each pixel, in millionths |
| `transforms.json` | Points in panel pixels, framebuffer pixels, display points, and AppKit global points, in millionths |
| `profile-synthetic-seed.json` | A synthetic seed profile; its bytes are its own canonical form |
| `schema-0.2/profile-synthetic-seed.json` | The same profile in schema 0.2, frozen, which still validates |
| `schema-0.4/profile-synthetic-hole.json` | A synthetic seed profile in schema 0.4: a `hole` cut-out attached to the interior, a circular contour of radius 12 px, and an OLED panel with an unverified `rgb-stripe` layout |
| `schema-0.4/profile-synthetic-none.json` | A refusal vector: a synthetic `reported` profile in schema 0.4 with cut-out kind `none`, no `contour` key, and an LCD panel whose layout names a photo by digest. It is well formed, and `notched validate` refuses it with `cutout-none-refused` alone; a test asserts the refusal |
| `reported-geometry-1/record-synthetic-native.json` | A synthetic reported-geometry record of a 3024 × 1964 panel at its native mode of 1512 × 982 pt, with a 184 × 32 pt notch: its bytes are its own canonical form, built with library version 0.3.0 |
| `reported-geometry-1/record-synthetic-scaled.json` | The same panel in a scaled mode, 2268 × 1473 px at 1134 × 736.5 pt, with the same notch in panel pixels |
| `shape-outline-synthetic.png` | A 1800 × 80 picture of that profile's outline in black on grey, with no colour profile, for `validate-shape --image`; macOS tests compare its decoded pixels with the picture the fixture draws, not its bytes |
| `profile-synthetic-seed.expected.json` | That profile's digest, coverage rasters for three modes, row spans, and SVG path digest |
| `schema-0.4/profile-synthetic-hole.expected.json` | The hole profile's digest, coverage rasters for 3024 × 1964, 1512 × 982 and 1800 × 1169, row spans, and SVG path digest |

The synthetic profiles and records describe no real display; a record's OS version and build are placeholders. Their status is `seed`, or `reported` for the `none` refusal vector. The `schema-0.4` and `reported-geometry-1` folders are separate from the top level, which holds the profile `notched` and the tests read as a profile directory.

The Swift test suite checks itself against these files. To regenerate them after an intended change, run the tests with `NOTCHED_WRITE_VECTORS=1` and review the diff before keeping it. The picture is written by macOS only: `NOTCHED_WRITE_VECTORS=1 swift test -c release --filter OutlinePictureVectorTests`.
