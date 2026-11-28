# Changelog

All notable changes to Notched are listed here, newest first. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/). Releases before 0.4.0 are listed by their tags.

## 0.4.0

### Added

- **Schema 0.4.** A profile can state its cut-out kind (`cutout`: `notch`, `hole`, or `none`, with an attachment) and describe its `panel`, including the subpixel layout and how it was verified. The default writer stays at schema 0.3, so profiles that need neither keep their bytes and still validate. New test vectors are under `vectors/schema-0.4/`.
- **Reported geometry.** A record of what macOS reports for a display, in one mode on one OS build, as a data product separate from a profile. `notched report` writes one, `notched compare` compares two, and the MCP server gains the `get_reported_geometry` tool. A record never raises a profile's status.
- **Model catalogue and `coverage`.** A catalogue of Mac models with sourced panel sizes, bundled with the profiles. `notched coverage` shows which models have profiles and records, counting distinct OS builds and modes.
- **NotchFit.** Fits a hole, a circle or a stadium, and sets the two sides of a notch apart. Mode and sides switch from the keys.
- **Interior-contour design tools.** `HoleModel` (circle and stadium), free rectangles that ring an interior cut-out on four sides, and fits of the two shapes to a contour. `ClearanceSide` gains `.above`.
- **Subpixel-layout cap.** An observer session on a panel whose subpixel layout no photo verified exports no higher than `seed`, and says why. `notched reduce --panel` reads the panel description that carries the layout.
- **Notched Measure.** Hole plans, hole seeds in the Seed picker, a panel description in the Report tab, and a full-screen view of the camera target.
- **`notched target`.** Draws the camera target a session expects.
- **`notched export --format coverage-png`.** Writes a profile's coverage as a deterministic greyscale PNG.
- **`notched release-assets`.** Writes the files a release of the published profiles carries (JSON, SVG outline, coverage PNG, and a digests file per profile, with a `SHA256SUMS`) and checks a written set with `--check`.
- **CI and release workflows.** `ci.yml` lints, tests, and compares the release files built on Linux and macOS. `release.yml` runs on a tag and attaches one archive and `SHA256SUMS` to a draft release.
- **Contribution kit.** `CONTRIBUTING.md`, `SECURITY.md`, issue forms for bugs, profiles, and records, and a pull request template.

### Changed

Each change below alters what an existing caller sees.

- **MCP arguments.** An argument of the wrong type, and a `null` argument, is a usage error naming the argument. `geometry: null` no longer means the geometry is absent.
- **Panel pixels.** A display or geometry given in `panel-px` is refused.
- **`--display`.** A `--display` option that a command ignores is a usage error and exits 2.
- **Row-mask names.** The environment variable that names a row-mask file is now `NOTCHED_ROW_MASK`, and the earlier variable is no longer read. `RowMask.decodeJSON` and `RowMask.encodeJSON` replace the two earlier functions, and Notched Measure's stored key for the row-mask file is renamed. No aliases remain.
- **`ClearanceSide`.** The public enum gains `.above`, so an exhaustive `switch` outside the module needs the new case.
- **Reported-profile fallback.** `Notch` no longer builds a profile from the rectangle macOS reports. Without a measured profile or an allowed seed, `Notch.source` is `reportedGeometry`, `profile` is nil, and `status` is `reported`.
- **Observer profiles.** A profile above `seed` made by an observer method needs a photo-verified `rgb-stripe` or `bgr-stripe` layout. Locally stored measured observer profiles without one stop validating (`observer-layout-unverified`) and drop out of lookups. No published profile is affected.
- **Profile ids.** A profile reduced with a panel description includes the panel block in the evidence its id is derived from, so the id differs from the one without a panel.
- **Raster modes.** `--mode` for `coverage` and `coverage-png` is limited to 16384 px a side, and larger is a usage error.
- **`--offset`.** Refused with the raster formats (`coverage`, `coverage-png`, `rows`).

### Known limits

The pull request that released 0.4.0 lists them under Known issues.
