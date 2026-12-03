# Examples

For developers who want a short Swift program built on Notched to run or copy. Two programs, in a package of their own so the libraries carry no dependency only the samples need. Both run on macOS 13 or later.

```sh
cd Examples
swift build -c release
```

## NotchHalo

A ring of light in Notched's purple, #5b3fc4, around this Mac's notch, from 6 to 14 px outside its outline, with a caption under it that says where the outline comes from. With a published profile measured or better for the Mac, the ring follows the measured outline and the caption gives its status and 95% error; without one it surrounds the rectangle macOS reports. A click or Esc quits.

```sh
swift run -c release NotchHalo
```

```
reported rectangle · no profile
```

`--profiles DIR` adds the valid profiles in a folder to the published ones, for a profile not yet published. `--allow-seed` lets a seed give the ring when no measured profile exists, from the published seeds and the ones Notched Measure and NotchFit keep; the caption then reads `seed · hand fit` or `seed · probe`. `--verbose` also prints the display mode, the notch macOS reports in points, and the panel-pixel and screen rectangles it lands on, for checking the ring's fit in a scaled display mode. On a Mac without a notch it prints `NotchHalo: no built-in display with a notch is active` and exits with status 1.

The whole program is `Notch.builtIn()` for the outline, `notch.ring(6, 14)` for the band, a borderless window at `notch.screenRect(padding: 64)`, and `DesignShape(ring, frame: notch.frame(padding: 64))` in SwiftUI. See [`NotchHalo/`](NotchHalo).

## mask-png

Draws the notch into a PNG of the whole built-in display, as the panel shows it: each pixel is darkened by the fraction of it the notch covers, from the profile's coverage raster for the image's size, so partly covered pixels along the edge are blended rather than cut. The blend is `c × (255 − a) / 255` for each colour channel, where `a` is the coverage as 8-bit alpha.

```sh
swift run -c release mask-png Screenshot.png --profile profile.json
```

The image can be from any display mode, and must have the panel's proportions. `--out FILE` names the output; by default it is the input's name with `-notch` added. A `seed` or `reported` profile is refused, since it is not the real outline. With the synthetic seed in `vectors/`:

```sh
swift run -c release mask-png Screenshot.png --profile ../vectors/profile-synthetic-seed.json
```

```
mask-png: synthetic-seed has status seed, not the real outline; pass --allow-seed to draw it
```

`--allow-seed` draws it anyway, and says so:

```
Screenshot-notch.png: synthetic-seed, status seed, not the real outline
```

With a profile measured or better, the line ends with its status. See [`mask-png/`](mask-png).

## Tests

```sh
swift test -c release
```

The tests run `mask-png` on a generated image and check its pixels against the coverage raster, check its refusals, and render NotchHalo's view offscreen, light and dark, for a measured profile and for the reported rectangle. With `NOTCHED_SNAPSHOTS=DIR` set, they also save those images as PNGs in `DIR`.
