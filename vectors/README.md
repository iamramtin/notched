# Test vectors

For anyone who implements the profile format in another language, to check it against language-neutral cases, released under CC0-1.0 (see `../LICENSE-DATA`). The rules they test are in `../docs/definition.md`.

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
| `schema-0.5/profile-synthetic-corners.json` | A synthetic seed profile in schema 0.5: the notch of the top-level seed, a `hand-fit` measurement, an OLED panel, and four corners, a circular pair on top (radius 40 px) and a superellipse pair below (radius 56 px, exponent 4). Describes no real display |
| `schema-0.5/profile-synthetic-none.json` | A synthetic `reported` profile in schema 0.5 with cut-out kind `none`, no `contour` key, and four circular corners of radius 40 px. It is valid: the same display in schema 0.4 is the refusal vector above. Describes no real display |
| `schema-0.5/profile-synthetic-island.json` | A synthetic seed profile in schema 0.5: an island-style stadium on the top edge, kind `hole` with attachment `top-edge`, 100 px between the round ends' centres and 36 px tall, its top side on y = 0, clockwise from the top side's left end, vertices 0.2 px apart. Describes no real display |
| `schema-0.5/profile-synthetic-hole-punch.json` | A synthetic seed profile in schema 0.5: a hole-punch circle of radius 14 px centred at (1480, 36), kind `hole` with attachment `interior`. Describes no real display |
| `reported-geometry-1/record-synthetic-native.json` | A synthetic reported-geometry record of a 3024 × 1964 panel at its native mode of 1512 × 982 pt, with a 184 × 32 pt notch: its bytes are its own canonical form, built with library version 0.3.0 |
| `reported-geometry-1/record-synthetic-scaled.json` | The same panel in a scaled mode, 2268 × 1473 px at 1134 × 736.5 pt, with the same notch in panel pixels |
| `shape-outline-synthetic.png` | A 1800 × 80 picture of that profile's outline in black on grey, with no colour profile, for `validate-shape --image`; macOS tests compare its decoded pixels with the picture the fixture draws, not its bytes |
| `profile-synthetic-seed.expected.json` | That profile's digest, coverage rasters for three modes, row spans, and SVG path digest |
| `schema-0.4/profile-synthetic-hole.expected.json` | The hole profile's digest, coverage rasters for 3024 × 1964, 1512 × 982 and 1800 × 1169, row spans, and SVG path digest |
| `schema-0.5/profile-synthetic-corners.expected.json` | The corners profile's digest, coverage rasters for the same three modes, row spans, and SVG path digest. Corners enter none of them: those derive from the contour alone |
| `schema-0.5/profile-synthetic-island.expected.json` | The island profile's digest, coverage rasters for the same three modes, row spans (one run in each of rows 0 to 35), and SVG path digest |
| `schema-0.5/profile-synthetic-hole-punch.expected.json` | The hole-punch profile's digest, coverage rasters for the same three modes, row spans (rows 22 to 49), and SVG path digest |

The synthetic profiles and records describe no real display; a record's OS version and build are placeholders. Their status is `seed`, or `reported` for the two `none` vectors. The `schema-0.4`, `schema-0.5`, and `reported-geometry-1` folders are separate from the top level.

## Folders as profile directories

Two kinds of command read a folder named by `--profiles`, and they treat a `.json` file that is not a profile differently.

- `identify`, `compare PROFILE-ID`, and the `notched-mcp` profile ids skip every `.json` file that is not a valid profile. `--profiles vectors` finds the profile `synthetic-seed` this way, and the Swift tests read the top level as a profile directory in this sense.
- `coverage` and `release-assets` refuse a `.json` file in the folder that is not a valid profile: they exit 1 with `profile` and name the first such file. `--profiles vectors` fails on `canonical-json.json`, and `--profiles vectors/schema-0.4` fails on `profile-synthetic-hole.expected.json`, and `--profiles vectors/schema-0.5` on `profile-synthetic-corners.expected.json`, the first of its `.expected.json` files by name.

The one folder here that holds only profile files is `schema-0.2`, so it works with every command: `notched release-assets --out DIR --profiles vectors/schema-0.2` writes the four files of `synthetic-seed`. To use another vector with `coverage` or `release-assets`, copy the profile file into a folder of its own.

## Digests in the expected files

The values in the `*.expected.json` files can be reproduced from the command line, except `totalCoverage`:

- `digest` is the profile's own `digest`: the SHA-256 of its compact canonical form without the `digest` field ([`definition.md`](../docs/definition.md#canonical-form-and-digest)).
- `alphaSHA256` is the SHA-256 of the 8-bit coverage pixels inside `bounds`, one byte per pixel, row by row from the top, with no header. `bounds` is `[x, y, width, height]` in framebuffer pixels, and a pixel is the coverage times 255, rounded. Decode the greyscale PNG from `notched export PROFILE --format coverage-png --mode MODE`, crop it to `bounds`, and hash the cropped bytes. The `values` of `notched export PROFILE --format coverage --mode MODE` have three decimals, so rounding them again does not reproduce the digest for every mode.
- `totalCoverage` is the sum of the unrounded coverage values of the mode, in millionths. The printed `values` are rounded to 0.001, so their sum differs: for `profile-synthetic-seed.json` at 3456 × 2234 the file holds 30394726324 and the printed values sum to 30394.610.
- `rowSpans` holds `[row, left, right, rowCoverage]` per panel row, in millionths: the numbers `notched export PROFILE --format rows` prints with three decimals.
- `svgPathSHA256` is the SHA-256 of the `d` attribute of the path in the document that `notched export PROFILE --format svg` writes (no `--offset`, no `--json`), as UTF-8 text with no trailing newline. The output of `--format svg-path` is a different path ([`definition.md`](../docs/definition.md#derived-geometry)) and does not match.

## Checking by command line

`transforms.json` holds points in millionths, and `notched transform` prints three decimals, so a command-line check agrees to 0.001 only. No `notched` command takes a polygon, so `rasterize.json` cannot be checked from the command line.

The Swift test suite checks itself against these files. To regenerate them after an intended change, run the tests with `NOTCHED_WRITE_VECTORS=1` and review the diff before keeping it. The picture is written by macOS only: `NOTCHED_WRITE_VECTORS=1 swift test -c release --filter OutlinePictureVectorTests`.
