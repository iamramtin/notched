# Command line

For anyone with `notched` installed ([Install](install.md)) who wants the one command for a job. Every command but `check`, which opens an app, takes `--json`, and none needs Screen Recording permission. `notched help` followed by a command shows its options; [`agents.md`](agents.md) has the JSON documents and exit statuses, and [`recipes.md`](recipes.md) answers longer questions.

Profile-based recipes below use the synthetic test profile in `vectors/`, which describes no real display, so they run on any Mac from the repository root.

## Everyday

| Command | Does | Recipe |
|---|---|---|
| `identify` | Lists each display, the rectangle macOS reports, and any published profile (macOS) | `notched identify` |
| `doctor` | Names this Mac's profile, what it is good for, and the next step; exits 4 with no profile | `notched doctor` |
| `check` | Opens NotchFit's edge check: the profile's outline as a one-pixel line over the whole screen, marked segment by segment (macOS; needs NotchFit built) | `notched check` ([Check a profile](check-a-profile.md)) |
| `report` | Prints what macOS reports about the built-in display as a record (macOS) | `notched report --out record.json` |
| `compare` | Sets a profile's box against the rectangle macOS reports, edge by edge | `notched compare PROFILE` |
| `show` | Summarises a profile: key, status, errors, shape | `notched show vectors/profile-synthetic-seed.json` |
| `validate` | Checks profiles, records (reported-geometry and visual-check), and catalogues against the schemas and the digest; `--profiles DIR` also checks a visual-check record against its profile, found by id and digest, or else by id alone (`profile-mismatch` when only an earlier digest is found, `profile-not-found` when no profile has the id) | `notched validate vectors/profile-synthetic-seed.json` |
| `export` | Writes the outline as SVG, SVG path data, or points, or a coverage raster | `notched export vectors/profile-synthetic-seed.json --format svg-path --offset 8` |

`PROFILE` is a profile id that `identify` lists, or a file path ([which commands take which](agents.md#profile-id-or-file-path)).

## Design

| Command | Does | Recipe |
|---|---|---|
| `design` | Segments, offsets by two methods, a ring, a smooth union, clearance, and fits | `notched design vectors/profile-synthetic-seed.json --offsets 4,8` |
| `transform` | Moves points between panel-px, framebuffer-px, display-pt, and global-pt | `notched transform --from panel-px --to display-pt --geometry 3024x1964,3024x1964,1512x982 1512,64` |
| `validate-shape` | Compares a drawn shape, or a picture of it (macOS), with a profile's outline | `notched validate-shape vectors/profile-synthetic-seed.json --image vectors/shape-outline-synthetic.png --ink 000000` |

## Measuring and maintenance

| Command | Does | Recipe |
|---|---|---|
| `target` | Draws the frames a camera session photographs | Takes a session file: [`contributing-profiles.md`](contributing-profiles.md) |
| `reduce` | Reduces observer trial logs or a camera session to a profile | Takes a session's logs: [`measuring.md`](measuring.md) |
| `models` | Which catalogued Mac models have profiles and records | `notched models --markdown` |
| `release-assets` | Writes, or checks, the release files of every published profile | `notched release-assets --out assets` |
| `mcp` | Runs the MCP server over standard input and output | `notched mcp` ([MCP server](mcp.md)) |

## Sample output

`notched doctor` on a MacBook Air 15-inch (M3), which has no published profile (exit status 4):

```
This Mac: Mac15,13, panel 2880×1864, macOS 26.5.2 (25F84)
Profile: none published for Mac15,13
Good for: The outline falls back to the rectangle macOS reports, which has square corners and is not the real shape; nothing here is measured.
Next: Make a profile: docs/check-a-mac.md
```

`notched transform --from panel-px --to display-pt --geometry 3024x1964,3024x1964,1512x982 1512,64`:

```
756.000,32.000
```

`notched validate-shape vectors/profile-synthetic-seed.json --image vectors/shape-outline-synthetic.png --ink 000000`:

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

`notched release-assets --out assets`, then `--check assets`:

```
Mac17,2-3024x1964-hand-fit-2026-11-07: 4 files
ok: assets holds a complete, unchanged release set
```
