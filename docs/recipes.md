# Recipes

The command line, one question at a time. For anyone who has `notched` installed ([README](../README.md#install)) and wants one command's output. Each output below is real: `identify` is from a MacBook Air 15-inch (M3) with a 2880 × 1864 panel, so it differs from one Mac to the next, and the rest are from the synthetic test profile in `vectors/`, which describes no real display. Every command also takes `--json`.

## Does this Mac have a notch, and is there a profile for it?

```sh
notched identify
```

```
Built-in Retina Display (1, main): Mac15,13, panel 2880×1864, vendor 1552, product 41045, mode 2880×1864, reported rectangle 156.0×28.0 pt at (642.0, 0.0)
```

The reported rectangle is the one macOS gives. Under each display come the published profiles for it, most trusted first, and with `--profiles DIR` those in a folder too; none is published for this Mac, so none is listed. On a 14-inch MacBook Pro (M5), a second line names the published seed: `  profile Mac17,2-3024x1964-hand-fit-2026-11-07: seed (not authoritative)`.

## Is this profile valid, and how far can it be trusted?

```sh
notched validate vectors/profile-synthetic-seed.json
```

```
vectors/profile-synthetic-seed.json: valid, status seed
```

Only `measured`, `corroborated`, and `validated` profiles may be presented as the real outline. A `seed` is a starting point.

## How does a profile compare with what macOS reports?

```sh
notched compare vectors/profile-synthetic-seed.json --record vectors/reported-geometry-1/record-synthetic-native.json
```

```
profile synthetic-seed (seed, not authoritative) against record reported-Test1,1-3024x1964-0A0-3024x1964-1512x982-60hz
profile bounds: 368×64 px at (1328, 0)
reported rectangle: 368×64 px at (1328, 0)
difference (profile minus record, panel px): left +0.000, top +0.000, right +0.000, bottom +0.000, width +0.000, height +0.000
a reported figure, never a pass mark: the record is what macOS says, the profile is the outline
```

The record is synthetic, like the profile. Each difference is the profile's edge minus the record's, in panel pixels, with x to the right and y down: a positive `right` means the profile reaches further right than the rectangle macOS reports. The command prints figures and never a verdict, and exits 0 whatever they are. Without `--record` it reads the built-in display. `notched report` prints that record, and its output is specific to the Mac that runs it, so no recipe shows it.

## The outline grown by 8 px, as SVG path data for a design tool

```sh
notched export vectors/profile-synthetic-seed.json --format svg-path --offset 8
```

```
M 1704.000 0.000 L 1704.000 0.250 L 1704.000 0.500 L 1704.000 0.750 L 1704.000 1.000 …
```

The path is in panel pixels, y down, one line long. `--format svg` writes a whole SVG document, and `--out FILE` writes to a file. [`definition.md`](definition.md#derived-geometry) says which operation each form records.

## How much room is there beside the notch, and how do offsets change its area?

```sh
notched design vectors/profile-synthetic-seed.json --offsets 4,8
```

```
synthetic-seed: status seed, not authoritative
spline residual: rms 0.076 px, max 0.474 px
side-right 0.00 to 43.25 px, mean curvature 0.0001 /px
corner-right 43.50 to 82.50 px, mean curvature 0.0511 /px
bottom 82.75 to 413.25 px, mean curvature -0.0001 /px
corner-left 413.50 to 452.50 px, mean curvature 0.0511 /px
side-left 452.75 to 496.00 px, mean curvature 0.0001 /px
offset +4.00 px: area 25338.9 px², deviation 0.0010 (polygon) 0.0199 (distance field), methods agree within 0.0272 px
offset +8.00 px: area 27334.1 px², deviation 0.0010 (polygon) 0.0155 (distance field), methods agree within 0.0195 px
free left at 4.00 px clearance: x 0.000, y 0.000, 1324.000 × 64.000 px
free right at 4.00 px clearance: x 1700.000, y 0.000, 1324.000 × 64.000 px
free below at 4.00 px clearance: x 0.000, y 68.000, 3024.000 × 1896.000 px
```

Each offset is computed by two independent methods; "methods agree within" is the largest distance between their results. The free rectangles are the room left beside and below the notch at the given clearance (`--clearance`, 4 px by default). [`design.md`](design.md) covers rings, smooth unions, fits, and an SVG preview.

## How much room is there round a hole, and what shape is it?

```sh
notched design vectors/schema-0.4/profile-synthetic-hole.json --offsets 4 --fit
```

```
synthetic-hole: status seed, not authoritative
spline residual: rms 0.001 px, max 0.002 px
corner-left 0.00 to 75.40 px, mean curvature 0.0833 /px
offset +4.00 px: area 804.2 px², deviation 0.0003 (polygon) 0.0014 (distance field), methods agree within 0.0013 px
free left at 4.00 px clearance: x 0.000, y 24.000, 1496.000 × 32.000 px
free right at 4.00 px clearance: x 1528.000, y 24.000, 1496.000 × 32.000 px
free below at 4.00 px clearance: x 0.000, y 56.000, 3024.000 × 1908.000 px
free above at 4.00 px clearance: x 0.000, y 0.000, 3024.000 × 24.000 px
fit circle: centre 1512.000, 40.000, radius 12.000; max deviation 0.001 px
fit stadium: no straight part, centre 1512.000, 40.000, radius 12.000; max deviation 0.001 px
fit bezier: 6 curves, max deviation 0.033 px
```

A hole has no edge to hang from, so the free rectangles ring it: `above` and `below` span the panel's width, and `left` and `right` fill the band between them, each 4 px from the outline. The fits are a circle and a stadium (a circle has no straight part, which the stadium line says) and Bézier curves; the notch models need a contour that meets the top edge. The one segment is named `corner-left` because the segment names come from the notch's vocabulary. The vector is a synthetic circle of radius 12 px and describes no real display. `--svg FILE` draws it. The picture shows the `above`, `left` and `right` rectangles; no `below` rectangle is drawn:

![The synthetic hole, a circle of radius 12 px, in black, with its 4 px offset outline, the Bézier fit in blue, and the free rectangles above, left and right of the hole in pale green](images/hole-fit.svg)

## Where does panel pixel (1512, 64) land in the display's points?

```sh
notched transform --from panel-px --to display-pt --geometry 3024x1964,3024x1964,1512x982 1512,64
```

```
756.000,32.000
```

`--geometry` is the panel's size, the display mode's framebuffer size, and its size in points; `--display ID` reads them from an active display instead. `display-pt` has its origin at the display's top-left, y down. `global-pt` uses AppKit's coordinates, origin at the main display's bottom-left, y up, so the same pixel lands at y 950 on a 982 pt display:

```sh
notched transform --from panel-px --to global-pt --geometry 3024x1964,3024x1964,1512x982 1512,64
```

```
756.000,950.000
```

## Does the shape on screen follow the outline?

`vectors/shape-outline-synthetic.png` is a picture of the synthetic profile's outline in black on grey, 1800 × 80 px with its top-left at the panel's. `--ink` is the shape's colour, `RRGGBB` in sRGB (a leading `#` is optional and case is ignored; it is left off here because an unquoted `#` starts a shell comment):

```sh
notched validate-shape vectors/profile-synthetic-seed.json --image vectors/shape-outline-synthetic.png --ink 000000
```

```
within: largest distance 0.464 px from synthetic-seed (tolerance 0.500)
  bottom 0.000 px
  corner-left 0.464 px
  corner-right 0.464 px
  side-left 0.354 px
  side-right 0.354 px
traced 864 vertices; 1 ink area, largest traced
note: the profile's status is seed: this compares against an outline that is not authoritative
```

With `--json` the same run prints one document. A client reads `within`, `maxDeviation`, `segments` (the largest distance per segment), and `traced.region`, the traced rectangle as `{x, y, width, height}`; numbers print with three decimals, and `note` appears only for a seed profile:

```json
{"authoritative":false,"digest":"sha256:a63d90a90cc9ebc738fda7e2eaa775cc054dc1e6bdce3d063dfebfb37947fae7","maxDeviation":0.464,"note":"the profile's status is seed: this compares against an outline that is not authoritative","ok":true,"profile":"synthetic-seed","profileArea":23381.082,"segments":{"bottom":0.000,"corner-left":0.464,"corner-right":0.464,"side-left":0.354,"side-right":0.354},"shapeArea":23381.253,"space":"panel-px","status":"seed","tolerance":0.500,"traced":{"assumedSRGB":true,"background":"808080","blobs":1,"convertedToSRGB":true,"ink":"000000","inkTolerance":16.000,"region":{"height":80,"width":1800,"x":0,"y":0},"sourceColorSpace":"untagged","vertices":864},"within":true}
```

A shape outside the tolerance is a result: `ok` is `true`, `within` is `false`, the command exits 1, and over MCP `isError` is `false`. Exit 1 also means a `file` or `profile` failure, which has `ok: false`; branch on `ok`, `error`, and `within`.

The outline of the largest area of that colour is traced, to a fraction of a pixel from the antialiased edge, and compared as a drawn shape would be. The synthetic outline is a staircase of whole-pixel rows, so the traced line cuts its corners by up to half a pixel; a smooth outline traces within about 0.15 px. A screenshot works the same: `screencapture -x capture.png`, then `--image capture.png` with the ink's colour. Pictures are converted to sRGB first, a picture that declares no colour space is taken as sRGB (`--json` says so in `traced.assumedSRGB`), and colours outside sRGB are clipped; reading a picture needs macOS. [`agents.md`](agents.md) lists the options, and [`definition.md`](definition.md) the rules.

## Which Mac models have a profile or records?

```sh
notched coverage --markdown
```

```
# Model coverage

Which catalogued Mac models have profiles and records. The committed copy of this file is the output of `notched coverage --markdown --records records`, run at the repository root for the published catalogue and profiles; regenerate it instead of editing it.

Catalogue digest: `sha256:b0adc1dda97450b665f37486a9b15bd4b5e32aab86b002817fa2adb320727720`. Profiles read: 1. Records read: 0.

| Model | Identifier | Panel (catalogue) | Expected kind | Records | OS builds | Modes | Best profile | Scope | Profile kind | Sources |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| MacBook Air (M1, 2020) | `MacBookAir10,1` | 2560 × 1600 | not sourced …
```

The output continues with the rest of the table, the models that match no catalogue row, and the numbered sources. It is from the published catalogue and profiles, not the synthetic profile. The command prints a row for each of the 21 catalogued models: the panel and expected kind the cited sources give (`not sourced` where none does), the records held as distinct record ids, OS builds, and modes, and the best profile with its status, scope, and its own cut-out kind. `[n]` in the last column refers to the numbered source list at the end. `--json` prints the same rows for a script, `--records DIR` adds records, and `--profiles DIR` adds profiles. [`definition.md`](definition.md#coverage) defines each field.

## Is a model catalogue valid?

```sh
notched validate Sources/NotchedProfiles/Catalogue/models.json
```

```
Sources/NotchedProfiles/Catalogue/models.json: valid catalogue, 21 models
```

The same check names the problem that breaks a rule the schema cannot express, such as `unknown-source` or `not-canonical`. A catalogue file of any other name is used with `notched coverage --catalogue FILE`. The path is relative to a checkout of the repository; from a release archive the file is `Notched_NotchedProfiles.bundle/Catalogue/models.json`, beside `notched`.

## The same from Swift

`Notch.builtIn()` in `NotchedMac` gives the built-in display's outline, status, and window frame in one call; [`design.md`](design.md) describes it, and [`Examples/`](../Examples) has two short programs built on it.
