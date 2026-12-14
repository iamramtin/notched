# Contributing profiles and records

For someone who wants to add a record or a profile to Notched, from a one-command record to a camera session. Notched takes two kinds of data. A reported record is what macOS reports about one display, written by one command. A profile is the measured outline of a display's cut-out. A record never raises a profile's status. Both are released under CC0-1.0 (see `LICENSE-DATA`).

A profile is published when it reaches status `measured` or better and passes `notched validate`; a seed may stand in for a display that has none (see Seed profiles). Published profiles live in `Sources/NotchedProfiles/Profiles/`, and the `NotchedProfiles` module ships them as `BundledProfiles`, so `Notch.builtIn()` finds a display's profile with no setup. The tests check that every file there is valid and seed or better. Published records live in `records/`.

## The five rungs

Each rung needs more equipment and time than the one before, and gives a stronger result. A contribution may stop at any rung.

| Rung | Tool | Gives | Status reached | Time | Needs | Goes to |
| --- | --- | --- | --- | --- | --- | --- |
| 1 Report | `notched report` | a record, `reported-geometry/1` | none: a record has no status | a minute | a Mac with a built-in display | `records/` |
| 2 Hand fit | NotchFit | a profile, method `hand-fit` (a hole fit is a separate file) | `seed` | minutes | a signed build of NotchFit | `Sources/NotchedProfiles/Profiles/`, only for a display with no measured profile |
| 3 Session | Notched Measure | an observer profile | `measured` with a photo-verified panel description; `seed` without, the cap named | about 90 minutes | a dark room, a seed, a panel description and a macro photo | `Sources/NotchedProfiles/Profiles/` |
| 4 Second session | Notched Measure, on another date | an observer profile reduced from both logs | `corroborated` when the checks pass | about 90 minutes | rung 3 done | `Sources/NotchedProfiles/Profiles/` |
| 5 Camera | `notched target` and Notched Measure | a camera profile, edge integration or photometry | `measured` | hours | a tripod, a camera that writes RAW, 16-bit TIFF or PFM | `Sources/NotchedProfiles/Profiles/` |

`notched validate` accepts `corroborated` and `validated` for a camera profile that meets their rules, but no command makes either status yet.

Not verified on hardware: the hole hand fit (the contour is checked against the shape the box describes, not against a real hole), the camera methods on a real panel (colour management, local dimming around the lit field, and brightness limiting are not modelled), and the subpixel layout (the photo's digest proves a photo existed, not what it shows). A reviewer may ask for the evidence behind any of them.

No sample evidence ships with Notched. `vectors/` holds no trial log, panel description, session file, or photo, so `reduce` (rungs 3 to 5) can be tried only on evidence from a Notched Measure session or a camera. Without the photos, `notched reduce session.json` exits 1 with `file` and `cannot read edge-1.tiff`, naming the first photo.

## Report a display

Rung 1 needs a Mac with a built-in display and the `notched` program. The default display size is not required: a record is made for the mode the display is in.

1. Get `notched` and put it on the `PATH`, from a checkout or a release archive, as [Install](install.md) shows. The steps below write `notched`.
2. Check that the built-in display is listed, with the Mac's model identifier:

   ```sh
   notched identify
   ```

3. Write the record. Any file name works:

   ```sh
   notched report --out record.json
   ```

   The command prints the record's `id` and digest and the reported figures, and writes the file. It changes no display mode. `notched report --contribute` writes the record to `<id>.json`, says what it holds (model, panel, OS build; nothing personal), and opens the "Submit a reported record" form with the record filled in; `--no-open` prints the address instead. The tool posts nothing: the form is reviewed and submitted by the person.
4. Check it:

   ```sh
   notched validate record.json
   ```

   ```
   record.json: valid record, reported-Mac15,13-2880x1864-25F84-2880x1864-1440x932-60hz
   ```

   The exit status is 0 when the record is valid. The words after `valid record,` are the record's `id`, which differs by model, OS build, and mode.
5. Rename the file to the id with `.json` added (`<id>.json`), and submit it (see [Submit](#submit)).

A record holds the model identifier, the panel size and the display's vendor and product, the OS version and build, the mode, the frame, the visible frame, the safe-area insets, the two auxiliary areas, and the cut-out rectangle derived from them. It holds no serial number, host name, user name, path, machine identifier, or date, and its schema has no field of free text. Never edit the file by hand; an edited record fails `notched validate` on its digest.

One record is kept per mode and OS build. Switch the display to another mode in System Settings and run the command again for a second record of the same panel. Coverage counts modes, OS builds, and distinct record ids, never devices, so a second Mac of the same model and mode adds nothing.

## Hand fit

Rung 2 makes a seed with NotchFit, which draws a dotted outline over the notch and sets it against the housing by eye. Build and sign it ([Build NotchFit](checking.md#build-notchfit)), then follow [`checking.md`](checking.md#on-a-mac-with-no-profile-yet), with the details in [`measuring.md`](measuring.md#the-seed). Every NotchFit card carries Start over (R) and Quit (Esc), and ⌘Q quits with nothing saved. NotchFit asks once for a handle and saves the seed as `seeds/<model>-<width>x<height>.json` under `~/Library/Application Support/Notched Measure`, or a hole fit as `seeds/<model>-<width>x<height>.hole.json`.

```sh
notched validate seed.json
```

```
seed.json: valid, status seed
```

A hand fit is a seed: method `hand-fit`, no measured error. It is published only when the display has no measured profile (see Seed profiles).

## Session

Rung 3 is a Notched Measure session on the Mac being measured, with no camera ([`measuring.md`](measuring.md)):

1. Make a seed with Run probe, or import a row-mask file as one, or use the rung 2 seed.
2. Run a session, about 90 minutes, from the seed.
3. Write the panel description (see [Subpixel layout](measuring.md#subpixel-layout)): photograph a white area of the panel through a macro lens so the stripe order shows, compute `shasum -a 256 photo.heic`, and write the technology, layout name, verification `photo`, and the digest into a file. In the Report tab, choose Panel description… for it. Without it the profile stays `seed`, and the report names the reason. Keep the photo outside the repository.
4. Export the profile, and export the trial logs as its evidence.
5. Validate it:

   ```sh
   notched validate profile.json
   ```

   ```
   profile.json: valid, status measured
   ```

6. Reduce the logs again without the app, as a check; with the same tool version the result is byte for byte the exported profile:

   ```sh
   notched reduce session.jsonl --panel panel.json --out again.json
   cmp again.json profile.json
   ```

7. Submit the profile (see [Submit](#submit)). Never commit the evidence.

## Second session

Rung 4 repeats rung 3 on another date and reduces both logs together:

```sh
notched reduce a.jsonl b.jsonl --panel panel.json --out profile.json --json
```

The status is `corroborated` when the logs are from two or more days, the tasks agree on the straight edges (`task-agreement`), and the observer's calibration allows it (`vernier-precision`, `fatigue`); `--json` lists each cap. A failed check leaves the status at `measured` or `seed`, with the reason named ([`measuring.md`](measuring.md#the-report)). Submit as in rung 3.

## Camera methods

This is rung 5. Edge integration and occlusion photometry measure the edge from photographs of a target shown on the panel. `notched target` draws the frames to photograph; `notched reduce` reads the photos of them. Both read one session file, so the frames are exactly the ones the reduction expects.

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

   `start` names a profile of any status whose contour lies within a few pixels of the edge, such as a seed from the panel probe or a hand fit; its key must have the session key's panel size. `id` null derives one from the key and the evidence digest. For photometry, set `method` to `photometry` and add `phases` (one `{"dx", "dy", "photo"}` entry per grid phase), `dark`, and `photometry` (`{"pitch": 4, "margin": 12, "referenceClearance": 3}`). Keep one photo of the edge target from the same camera position in `photos`, for the homography. The target fields and the photometry `pitch` and `margin` must be integers, and `referenceClearance` a number (a decimal is fine, default 3): `margin`, `gap` and `photometry.margin` at least 0 and below half the panel's shorter side, `fiducialSide` from 1 to that side, `perSide` from 1 with `perSide` times `fiducialSide` at most that side, `pitch` from 1 to 16. Anything else is a usage error naming the field.

3. Draw the frames:

   ```sh
   notched target session.json --out target --json
   ```

   Each frame is an 8-bit greyscale PNG at the panel's size, 255 lit and 0 dark, and the same session gives the same bytes. The command writes no profile and measures nothing. For photometry it draws every grid phase, whatever `phases` lists: `pitch` 4 with two `phases` entries still gives 16 `phase-DX-DY.png` files, 18 frames with `edge.png` and `dark.png`, and `--json` lists all 18. `reduce` needs a photo for each phase, and a session with fewer entries is refused with exit 2 and `session: photometry needs one photo for each of the 16 phases`. `--json` lists the layout (the lit field, the fiducial centres, the sides that carry them), the photometry area, and each file with its SHA-256.

   | File | Shows | Session field |
   | --- | --- | --- |
   | `edge.png` | the lit field and its fiducials | each entry of `photos` (edge integration); the one entry of `photos` (photometry) |
   | `dark.png` | nothing lit (photometry only) | `dark` |
   | `phase-DX-DY.png` | one pixel in every `pitch` lit in each direction, inside the photometry area (photometry only); one file for each of the `pitch` × `pitch` grid phases | the photo of the `phases` entry with that `dx` and `dy` |

   ![The edge-integration target of a session that starts from the synthetic seed, reduced to 1024 px wide: a small lit field at the top edge where the notch is, with dotted fiducial marks beside and below it, on a black panel](images/camera-target.png)

4. Show each frame one to one on the panel with Notched Measure: Measure tab, "Show camera target…", choose the session file. The display must run at its default size, so that each screen pixel sits on one panel pixel, and the session key must name that model and panel size. Turn off True Tone and automatic brightness first. The arrow keys move between frames, H shows the hint line, which starts hidden (keep it hidden for each photo, since it is lit), and Esc closes the viewer. The viewer records nothing and asks for no permission.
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

8. Submit the profile as [Submit](#submit) describes, with the command lines used. Never commit the evidence.

The target frames are deterministic too: `notched target` run twice gives byte-identical files. The tests reduce synthetic photographs of the frames, with a known camera pose per photo, blur, and noise, and check the recovered outline against the housing drawn. No photograph of a real panel has been taken with the tool yet, so the display path is unverified: colour management, local dimming around the lit field, and brightness limiting are not modelled.

Reduction is deterministic: the same evidence, session, and tool version give byte-identical profiles, whatever order the photos are listed in. A reviewer re-runs it from the evidence to check a profile ([`reviewing-profiles.md`](reviewing-profiles.md)). Profiles reduced before 0.3.0 name tool version 0.0.0.

## What a profile may contain

- The display's model identifier, panel size, and display vendor and product numbers, as `notched identify` reports them.
- The contour, coverage, errors, and parallax that reduction produced.
- Measurements: method, tool version, date, and a contributor handle. A handle is letters, digits, `_` and `-`, up to 39 characters, never a real name.
- Schema 0.4's `cutout`: the kind (`notch` or `hole`) and how it attaches to the panel. Kind `none`, a notchless panel with no contour, is valid from schema 0.5 and refused before it (`cutout-none-refused`); the catalogue's `expectedCutout` also states that a model has no cut-out.
- Schema 0.4's `panel`: the technology (`lcd`, `mini-led-lcd`, or `oled`) and, if known, the subpixel layout's name and whether a photo checked it. A photo is recorded by digest only; keep it outside the repository.
- Schema 0.5's `panel.corners`: the four outer corners, each a circular or superellipse curve with a radius in panel pixels. They are hand-fit and carry no error of their own, so a profile's status does not cover them. See [`definition.md`](definition.md#panel).
- An evidence digest: a SHA-256 over the evidence files' own digests and the session's parameters.

A profile never contains a serial number, a host name, a file path, a real name, or an email address. `notched reduce` records evidence by digest only. Keep the evidence itself outside the repository.

## Submit

A record goes in as a pull request that adds `records/<id>.json`, or through the "Submit a reported record" issue form for a contributor without git: the maintainer commits the pasted bytes and validates them again. A profile goes in as a pull request that adds one file to `Sources/NotchedProfiles/Profiles/`; the "Submit a profile" issue form opens the review for a contributor without git, and the maintainer opens the pull request. A profile is too large for the issue body, which GitHub limits to 65,536 characters (the published hand fit is 215,085 bytes), so the form takes the file as an attachment (renamed to end in `.txt`, or zipped) or a link to a gist, and the digest from the first line of `notched show FILE`. The maintainer runs `notched show` on the downloaded file and compares the digest. The pull request template carries the checklist. A question about a profile that fails validation, or about a measuring session that went wrong, goes in the "Bug report" issue form, with "A profile that fails validation" or "A measuring session or a NotchFit hand fit" chosen.

Before opening either:

1. `notched validate FILE` exits 0.
2. Regenerate the coverage table from the repository root, and commit it with the file: `notched models --markdown --records records > docs/coverage.md`. A test fails when the table differs from the command's output.
3. A new catalogue row needs a cited source (see Model catalogue rows).
4. Never edit a published profile or record. A new measurement is a new file.
5. Never commit evidence: trial logs, photos, session files, and start profiles stay with the contributor. A reviewer asks for them in the pull request or issue conversation. Observer evidence is the trial logs as a zip; with a panel description, `panel.json` and the macro photo its `photoDigest` names; camera evidence is the session file, its start profile, and the photos. Photos go by a link the contributor controls. A reviewer reduces them again and compares digests ([`reviewing-profiles.md`](reviewing-profiles.md)).

## Seed profiles

Notched Measure keeps the seeds it makes in `~/Library/Application Support/Notched/seeds`. A seed may also be copied to `profiles/local/`, which version control ignores. A seed is published only when a display has no measured profile, as a stand-in for one unit, and a measured profile replaces it. `Notch` never gives a published seed as the outline unless the caller passes `allowSeed`.

A hand fit made with NotchFit is a seed: method `hand-fit`, status `seed`, no measured error. `notched validate` refuses it at any higher status. Only a Notched Measure session or a camera reduction can make a profile `measured`. A hole fit made with NotchFit is a seed too, at schema 0.4 with `cutout` hole and attachment interior. It is saved to its own file, `<model>-<width>x<height>.hole.json`, and never as the display's seed.

## Model catalogue rows

A row of [`models.json`](../Sources/NotchedProfiles/Catalogue/models.json) is a Mac model identifier with the sources that give it.

1. Add the source under `sources`: publisher, title, `read` as the day it was read, what it `supports`, `dated` as the source gives it when the page prints a date (leave it out otherwise), `url` (required), and `quote` when one run of the page's text carries the value; check the quote against the page as served. List sources in id order; `notched validate` reports `sources-unsorted` otherwise.
2. Add the model with its `identifierSources`. Add `panel` or `expectedCutout` only when a cited source states the value; otherwise leave the key out, and the table shows `not sourced`. Source id lists are sorted.
3. Write the file in [canonical form](definition.md#model-catalogue) (sorted keys, two-space indent, arrays and objects of scalars on one line, one final newline) and check it with `notched validate Sources/NotchedProfiles/Catalogue/models.json`. The expected kind is documentary: it never replaces a measured outline.

   The path in step 3 needs a checkout of the repository: with a release archive the command exits 1 with `cannot read`. The archive holds the same file as `Notched_NotchedProfiles.bundle/Catalogue/models.json`, beside `notched`, and `notched validate` accepts that path. For profiles, `notched release-assets --profiles Notched_NotchedProfiles.bundle/Profiles` works the same way; that folder also holds a `README.md`, which `release-assets` ignores.
4. Regenerate the table from the repository root: `notched models --markdown --records records > docs/coverage.md`. The same step is needed after adding a profile or a record, since the table lists both; a test fails when `docs/coverage.md` differs from the command's output.
