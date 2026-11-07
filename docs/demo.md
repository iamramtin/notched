# Demo: from a hand fit to a ring

Make a seed for this Mac with NotchFit, check it, and draw a ring around the notch with it. Requires a MacBook with a notch at its default display size, and Swift 6.0 or later.

## 1. Fit the notch

Build and open NotchFit (see [Signing NotchFit](../CONTRIBUTING.md#signing-notchfit)):

```sh
cd apps/NotchFit
NOTCHED_SIGN_IDENTITY="Notched Development" sh scripts/build-app.sh
open build/NotchFit.app
```

A dotted outline appears over the notch. Press ← until the dots touch the housing on both sides, then Return for the corners, Return for the shoulders, and Return again to review. Return a last time to save. The seed goes to `~/Library/Application Support/Notched Measure/seeds/`, as `<model>-<width>x<height>.json`. A seed already there is kept as `.previous.json`.

![The dots, too wide and then snug](images/notchfit-dots.png)

## 2. Check the seed

```sh
cd "$HOME/Library/Application Support/Notched Measure/seeds"
notched validate Mac17,2-3024x1964.json
```

```
Mac17,2-3024x1964.json: valid, status seed
```

```sh
notched show Mac17,2-3024x1964.json
```

```
Mac17,2-3024x1964-hand-fit-2026-11-07  sha256:918ee227f52b712b134eaf2068759fe2e27347c20a4c086152ee7c104ec67813
status: seed (not authoritative: never presented as the real outline)
key: Mac17,2, panel 3024×1964, vendor 1552, product 41052
contour: 4414 vertices, area 23448.993 px²
error (95th percentile): straight not measured, corner not measured, coverage RMS not measured
parallax: not measured
alignment: none
Instrument verification: none
measurements: hand-fit 0.1.0 2026-11-07 by iamramtin
```

A hand fit has no measured error, and its status stays `seed`.

## 3. Draw a ring with it

NotchHalo draws a ring around the notch. With `--allow-seed` it uses the seed:

```sh
cd Examples
swift run -c release NotchHalo --allow-seed
```

```
seed · hand fit
```

Without the flag, the ring surrounds the rectangle macOS reports and the caption says `reported rectangle · seed not shown`. A click or Esc quits.

From your own code, pass `allowSeed: true` to `Notch.builtIn`, as the [README](../README.md#use-it-from-swift) shows.
