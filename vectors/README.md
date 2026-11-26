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
| `shape-outline-synthetic.png` | A 1800 × 80 picture of that profile's outline in black on grey, with no colour profile, for `validate-shape --image`; macOS tests compare its decoded pixels with the picture the fixture draws, not its bytes |
| `profile-synthetic-seed.expected.json` | That profile's digest, coverage rasters for three modes, row spans, and SVG path digest |

The synthetic profile describes no real display, and its status is `seed`.

The Swift test suite checks itself against these files. To regenerate them after an intended change, run the tests with `NOTCHED_WRITE_VECTORS=1` and review the diff before keeping it. The picture is written by macOS only: `NOTCHED_WRITE_VECTORS=1 swift test -c release --filter OutlinePictureVectorTests`.
