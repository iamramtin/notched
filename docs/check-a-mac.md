# Check a Mac

For anyone who wants to know what Notched knows about this Mac's notch, and how to give it a better outline. The commands assume `notched` is on the `PATH` ([Install](install.md)). [`checking.md`](checking.md) has the full walk-through, from the signing certificate to the ring on screen.

## This Mac

```sh
notched doctor
```

```
This Mac: Mac15,13, panel 2880×1864, macOS 26.5.2 (25F84)
Profile: none published for Mac15,13
Good for: The outline falls back to the rectangle macOS reports, which has square corners and is not the real shape; nothing here is measured.
Next: Make a profile: docs/check-a-mac.md
```

The output is from a MacBook Air 15-inch (M3); it exits 4 because no profile matches. A Mac the catalogue states has no cut-out has nothing to profile: `doctor` says `none`, `measured`, and exits 0. `notched identify` lists every display and any published profile, and `notched report` prints what macOS reports in full:

```sh
notched report
```

```
reported-Mac15,13-2880x1864-25F84-2880x1864-1440x932-60hz  sha256:e5fcafa13e8501908ad940dfe4bcffb9550b8599b5d7ba5b6a48c44dee5a41c2
key: Mac15,13, panel 2880×1864, vendor 1552, product 41045
os 26.5.2 (25F84)
mode: 2880×1864 px, 1440×932 pt, backing scale 2, native, 60 Hz
frame: 1440×932 pt
visible frame: 1440×903 pt at (0, 29)
safe area insets: top 28, left 0, bottom 0, right 0 pt
top left area: 642×28 pt at (0, 0)
top right area: 642×28 pt at (798, 0)
reported rectangle: 312×56 panel px at (1284, 0)
reported geometry: what macOS says, never the real outline
```

| Field | Means |
|---|---|
| Model | The Mac's model identifier, such as `Mac15,13` |
| Panel | The display's native size in pixels |
| Vendor, product | The display's vendor and product numbers, from macOS |
| Mode | The framebuffer size the display runs in now; `native` is one screen pixel per panel pixel |
| Reported rectangle | The notch as macOS describes it, in points and panel pixels; never the real outline |

A point is two panel pixels at the default size here, so `identify`'s 156.0 × 28.0 pt is `report`'s 312 × 56 panel px. A Mac with no notch lists its display without a reported rectangle ([`checking.md`](checking.md#on-a-mac-with-no-notch)).

## This notch against its profile

On a Mac with a published profile, `notched compare PROFILE` sets the profile's box against the reported rectangle, edge by edge, in panel pixels, and exits 0 whatever the figures. The profile of another panel is refused with exit status 2:

```sh
notched compare Mac17,2-3024x1964-hand-fit-2026-11-07
```

```
notched: profile Mac17,2-3024x1964-hand-fit-2026-11-07 is for Mac17,2, panel 3024×1964; this display is Mac15,13, panel 2880×1864
```

A real pair never gives zeros: the rectangle has square corners, and a hand fit is set in whole pixels. [`checking.md`](checking.md#this-notch-against-its-profile) reads each figure.

## Make a profile

| Tool | Gives | Effort |
|---|---|---|
| NotchFit | A `seed`: a dotted outline set against the housing by hand | Minutes; a signed local build ([`checking.md`](checking.md#build-notchfit)); Start over (R) and Quit (Esc) are on every card ([controls](checking.md#on-a-mac-with-no-profile-yet)) |
| Notched Measure | A `measured` profile with 95% bounds | One session of about 90 minutes in a dark room, plus one close-up photo of the subpixels ([`measuring.md`](measuring.md)) |

NotchHalo, in [`Examples/`](../Examples), draws a ring round the notch from a profile or seed, so a misfit shows: a hidden dot means the outline is too small there, a gap means too big. [`checking.md`](checking.md#on-a-mac-with-no-profile-yet) walks through a hand fit to the ring. [`contributing-profiles.md`](contributing-profiles.md) sends the result.

## How far to trust a profile

| Status | Means | Presented as the real outline |
|---|---|---|
| `reported` | Only the rectangle macOS reports | No |
| `seed` | A starting point, such as a probe or a hand fit | No |
| `measured` | One session of a measurement method, with its error | Yes |
| `corroborated` | Two independent sessions or methods that agree | Yes |
| `validated` | Corroborated, and the method checked against a shape of known geometry | Yes |

Every result carries its status, and a seed stays a seed through every operation. No measured profile is published yet. [`definition.md`](definition.md) defines each level.

## Questions

**Why not use the rectangle macOS reports?** A mask drawn from it blacks out pixels the panel shows and misses the corners' shape, which shows in screenshots, recordings, and designs close to the notch.

**Does measuring need a camera?** No camera session. Notched Measure uses the panel and the observer's eye. Reaching `measured` needs one close-up photo of the panel's subpixels, through a magnifier or macro lens.
