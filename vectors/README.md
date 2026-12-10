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
| `schema-0.5/profile-synthetic-corners.json` | A synthetic seed profile in schema 0.5 with `corners`: the top left a hand fit at `seed`, the top right not measured, the two lower corners measured by `edge-integration`, each outline a quarter circle of radius 20 px spaced under 0.25 px |
| `schema-0.5/profile-synthetic-corner-no-method.json` | A refusal vector: the same profile with no `method` on the bottom-right corner. It is well formed for the schema, and `notched validate` refuses it with `corner-method-missing` alone; a test asserts the refusal |
| `schema-0.5/profile-synthetic-corner-outside.json` | A refusal vector: the same profile with the bottom-right outline moved 10 px to the right, off the panel. It is well formed for the schema, and `notched validate` refuses it with `corner-outline-bounds` alone; a test asserts the refusal |
| `schema-0.5/profile-synthetic-corners.expected.json` | The corners profile's digest, coverage rasters for 3024 × 1964, 1512 × 982 and 1800 × 1169, row spans, and SVG path digest (they derive from the contour; `corners` adds nothing to them) |
| `visual-check-1/record-synthetic-crisp.json` | A synthetic visual-check record of `profile-synthetic-seed.json` in `crisp` style: a mix of `fits`, `does-not-fit` (with and without a `misfit`), and `not-checked`. Its bytes are its own canonical form, and `notched validate` accepts it |
| `visual-check-1/record-synthetic-glow.json` | The same check in `glow` style, which is not for judging: every segment is `not-checked` |
| `visual-check-1/record-synthetic-glow-marked.json` | A refusal vector: a `glow` record that marks a segment. It is well formed for the schema, and `notched validate` refuses it with `glow-not-for-judging` alone; a test asserts the refusal |
| `visual-check-1/record-synthetic-duplicate.json` | A refusal vector: a record that lists `top-edge` twice. It is well formed for the schema, and `notched validate` refuses it with `segment-duplicate` alone; a test asserts the refusal |
| `visual-check-1/record-synthetic-ring-on-notch.json` | A refusal vector: a record of `profile-synthetic-seed.json`, a notch, that marks `cutout-ring`. Alone it is valid; `notched validate --profiles vectors` refuses it with `segment-not-in-profile` alone, and a test asserts the refusal |
| `reported-geometry-1/record-synthetic-native.json` | A synthetic reported-geometry record of a 3024 × 1964 panel at its native mode of 1512 × 982 pt, with a 184 × 32 pt notch: its bytes are its own canonical form, built with library version 0.3.0 |
| `reported-geometry-1/record-synthetic-scaled.json` | The same panel in a scaled mode, 2268 × 1473 px at 1134 × 736.5 pt, with the same notch in panel pixels |
| `edge-line-1/synthetic-notch.json`, `synthetic-hole.json`, `synthetic-corners.json` | The crisp edge line of `profile-synthetic-seed.json`, `schema-0.4/profile-synthetic-hole.json` and `schema-0.5/profile-synthetic-corners.json` on the panel's own 3024 × 1964 grid: every lit pixel's alpha (0 to 255, partly covered pixels included) as `rows` of `[y, x, hex, x, hex, ...]` with one run of 2-hex-digit alpha bytes per `x`, the digest of all the alpha bytes, and the outline's segments (indices into the outline, `unmeasured` for a corner the profile does not measure). See [`../docs/definition.md`](../docs/definition.md#edge-line) |
| `shape-outline-synthetic.png` | A 1800 × 80 picture of that profile's outline in black on grey, with no colour profile, for `validate-shape --image`; macOS tests compare its decoded pixels with the picture the fixture draws, not its bytes |
| `profile-synthetic-seed.expected.json` | That profile's digest, coverage rasters for three modes, row spans, and SVG path digest |
| `schema-0.4/profile-synthetic-hole.expected.json` | The hole profile's digest, coverage rasters for 3024 × 1964, 1512 × 982 and 1800 × 1169, row spans, and SVG path digest |

The synthetic profiles and records describe no real display; a record's OS version and build are placeholders. Their status is `seed`, or `reported` for the `none` refusal vector. The `schema-0.4`, `schema-0.5`, `reported-geometry-1`, and `visual-check-1` folders are separate from the top level. Schema 0.2, 0.3, and 0.4 profiles keep their digests under schema 0.5: the digests in `profile-synthetic-seed.expected.json` and `schema-0.4/profile-synthetic-hole.expected.json` are unchanged, and a test checks them.

## Folders as profile directories

Two kinds of command read a folder named by `--profiles`, and they treat a `.json` file that is not a profile differently.

- `identify`, `compare PROFILE-ID`, and the `notched-mcp` profile ids skip every `.json` file that is not a valid profile. `--profiles vectors` finds the profile `synthetic-seed` this way, and the Swift tests read the top level as a profile directory in this sense.
- `coverage` and `release-assets` refuse a `.json` file in the folder that is not a valid profile: they exit 1 with `profile` and name the first such file. `--profiles vectors` fails on `canonical-json.json`, and `--profiles vectors/schema-0.4` fails on `profile-synthetic-hole.expected.json`. `schema-0.5` is a folder of the same kind, whose `profile-synthetic-corner-no-method.json` and `profile-synthetic-corner-outside.json` are not valid, so `--profiles vectors/schema-0.5` fails on them as well.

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
