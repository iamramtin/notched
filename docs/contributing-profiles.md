# Contributing profiles

A profile is published when it reaches status `measured` or better and passes `notched validate`; a seed may stand in for a display that has none (see Seed profiles). Published profiles live in `Sources/NotchedProfiles/Profiles/`, and the `NotchedProfiles` module ships them as `BundledProfiles`, so `Notch.builtIn()` finds a display's profile with no setup. The tests check that every file there is valid and measured or better. Profiles and test vectors are released under CC0-1.0.

## What a profile may contain

- The display's model identifier, panel size, and display vendor and product numbers, as `notched identify` reports them.
- The contour, coverage, errors, and parallax that reduction produced.
- Measurements: method, tool version, date, and a contributor handle.
- Schema 0.4's `cutout`: the kind (`notch` or `hole`) and how it attaches to the panel. A `none` profile, for a display with no cut-out, has no contour and status `reported`, so it is never published.
- Schema 0.4's `panel`: the technology (`lcd`, `mini-led-lcd`, or `oled`) and, if known, the subpixel layout's name and whether a photo checked it. A photo is recorded by digest only; keep it outside the repository.
- An evidence digest: a SHA-256 over the evidence files' own digests and the session's parameters.

A profile never contains a serial number, a host name, a file path, a real name, or an email address. `notched reduce` records evidence by digest only. Keep the evidence itself outside the repository.

## Make a profile

Notched Measure makes a profile on the Mac being measured, with no camera ([`measuring.md`](measuring.md)):

1. Make a seed with Run probe, or import a Shot mask as one.
2. Run a session, about 90 minutes, from the seed.
3. In the Report tab, choose the panel description (Panel description…), a file that states the subpixel layout and the photo that verified it ([`measuring.md`](measuring.md#subpixel-layout)). Without it the profile stays `seed`, and the report names the reason.
4. Export the profile, and export the trial logs as its evidence.
5. Validate it:

   ```sh
   notched validate profile.json
   ```

   ```
   profile.json: valid, status measured
   ```

6. Place the profile in `Sources/NotchedProfiles/Profiles/` and open a pull request. Never commit the evidence; a reviewer may ask for the trial logs to reduce them again, and for the photo whose digest the panel description names.

## Camera methods

Edge integration and occlusion photometry measure the edge from photographs of a target shown on the panel. `notched target` draws the frames to photograph; `notched reduce` reads the photos of them. Both read one session file, so the frames are exactly the ones the reduction expects.

1. Run `notched identify` on the Mac and note the key of the display to measure.
2. Write a session file beside the photos, with the photos' names chosen in advance. Paths in it are relative to it:

   ```json
   {
     "method": "edge-integration",
     "id": null,
     "scope": "device",
     "contributor": "handle",
     "date": "2026-11-03",
     "key": {"modelIdentifier": "Mac17,2", "panelWidth": 3024, "panelHeight": 1964, "displayVendor": 1552, "displayProduct": 41052},
     "fingerprint": {"reportedNotch": {"x": 665, "y": 0, "width": 185, "height": 32}, "scale": 2},
     "start": "start.profile.json",
     "target": {"margin": 24, "gap": 24, "perSide": 4, "fiducialSide": 8},
     "photos": ["edge-1.tiff", "edge-2.tiff", "edge-3.tiff"]
   }
   ```

   `start` names a profile of any status whose contour lies within a few pixels of the edge, such as a seed from the panel probe or a hand fit; its key must have the session key's panel size. `id` null derives one from the key and the evidence digest. For photometry, set `method` to `photometry` and add `phases` (one `{"dx", "dy", "photo"}` entry per grid phase), `dark`, and `photometry` (`{"pitch": 4, "margin": 12, "referenceClearance": 3}`). Keep one photo of the edge target from the same camera position in `photos`, for the homography. Target and photometry fields must be integers: `margin`, `gap` and `photometry.margin` at least 0 and below half the panel's shorter side, `fiducialSide` from 1 to that side, `perSide` from 1 with `perSide` times `fiducialSide` at most that side, `pitch` from 1 to 16. Anything else is a usage error naming the field.

3. Draw the frames:

   ```sh
   notched target session.json --out target --json
   ```

   Each frame is an 8-bit greyscale PNG at the panel's size, 255 lit and 0 dark, and the same session gives the same bytes. The command writes no profile and measures nothing. `--json` lists the layout (the lit field, the fiducial centres, the sides that carry them), the photometry area, and each file with its SHA-256.

   | File | Shows | Session field |
   | --- | --- | --- |
   | `edge.png` | the lit field and its fiducials | each entry of `photos` (edge integration); the one entry of `photos` (photometry) |
   | `dark.png` | nothing lit (photometry only) | `dark` |
   | `phase-DX-DY.png` | one pixel in every `pitch` lit in each direction, inside the photometry area (photometry only) | the `phases` entry with that `dx` and `dy` |

4. Show each frame one to one on the panel with Notched Measure: Measure tab, "Show camera target…", choose the session file. The display must run at its default size, so that each screen pixel sits on one panel pixel, and the session key must name that model and panel size. Turn off True Tone and automatic brightness first. The arrow keys move between frames, H shows the hint line, which starts hidden (keep it hidden for each shot, since it is lit), and Esc closes the viewer. The viewer records nothing and asks for no permission.
5. Photograph each frame from a tripod, square to the panel, with focus and exposure locked and the white below clipping. For edge integration, take three or more photos of `edge.png` from different camera positions. For photometry, take `edge.png`, `dark.png`, and each phase from the same position without moving the camera. A photo must be upright within about 10 degrees and show every fiducial.
6. Convert the photos to 16-bit linear TIFF, or to PFM. JPEG and HEIC are refused because their tone curves and compression move edges.
7. Reduce and validate:

   ```sh
   notched reduce session.json --out profile.json --json
   notched validate profile.json
   ```

   ```
   profile.json: valid, status measured
   ```

8. Place the profile in `Sources/NotchedProfiles/Profiles/` and open a pull request with the command lines used. Never commit the evidence.

The target frames are deterministic too: `notched target` run twice gives byte-identical files. The tests reduce synthetic photographs of the frames, with a known camera pose per photo, blur, and noise, and check the recovered outline against the housing drawn. No photograph of a real panel has been taken with the tool yet, so the display path is unverified: colour management, local dimming around the lit field, and brightness limiting are not modelled.

Reduction is deterministic: the same evidence, session, and tool version give byte-identical profiles, whatever order the photos are listed in. A reviewer can re-run it from the evidence to check a profile. Profiles reduced before 0.3.0 name tool version 0.0.0.

## Seed profiles

Notched Measure keeps the seeds it makes in `~/Library/Application Support/Notched Measure/seeds`. A seed may also be copied to `profiles/local/`, which version control ignores. A seed is published only when a display has no measured profile, as a stand-in for one unit, and a measured profile replaces it. `Notch` never gives a published seed as the outline unless the caller passes `allowSeed`.

A hand fit made with NotchFit is a seed: method `hand-fit`, status `seed`, no measured error. `notched validate` refuses it at any higher status. Only a Notched Measure session or a camera reduction can make a profile `measured`. A hole fit made with NotchFit is a seed too, at schema 0.4 with `cutout` hole and attachment interior. It is saved to its own file, `<model>-<width>x<height>.hole.json`, and never as the display's seed.

## Model catalogue rows

A row of [`models.json`](../Sources/NotchedProfiles/Catalogue/models.json) is a Mac model identifier with the sources that give it.

1. Add the source under `sources`: publisher, title, `read` as the day it was read, what it `supports`, `dated` as the source gives it when the page prints a date (leave it out otherwise), and `url` and `quote` when the page has them. List sources in id order; `notched validate` reports `sources-unsorted` otherwise.
2. Add the model with its `identifierSources`. Add `panel` or `expectedCutout` only when a cited source states the value; otherwise leave the key out, and the table shows `not sourced`. Source id lists are sorted.
3. Write the file in [canonical form](definition.md#model-catalogue) (sorted keys, two-space indent, arrays and objects of scalars on one line, one final newline) and check it with `notched validate Sources/NotchedProfiles/Catalogue/models.json`. The expected kind is documentary: it never replaces a measured outline.
4. Regenerate the table from the repository root: `notched coverage --markdown --records records > docs/coverage.md`. The same step is needed after adding a profile or a record, since the table lists both; a test fails when `docs/coverage.md` differs from the command's output.
