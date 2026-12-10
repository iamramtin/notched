# Check a profile on this Mac

For someone who has just installed Notched and wants to know how far to trust its outline on their own Mac. The page walks from a one-time signing certificate to a dotted outline and a ring drawn over the notch, and says what each misfit means. It also covers a Mac that has no profile yet, and a Mac that has no notch.

The commands assume `notched` is installed ([Install](install.md)) and are run from the repository root.

## One-time setup

NotchFit is signed with a stable certificate, and so is Notched Measure. Neither app needs a permission: they draw on the screen and read display facts, and never capture the screen. The build scripts refuse to sign ad hoc, because an ad-hoc signature changes with every build and macOS keys an app's settings to its signature.

Run `security find-identity -v -p codesigning` first. The build scripts sign with whichever identity `NOTCHED_SIGN_IDENTITY` names, so any listed code-signing identity works, and the name is the quoted text on its line, in full (for an Apple Development certificate, `Apple Development: Name (ID)`). Use one that stays the same between builds and is not tied to other work: an identity a team rotates or revokes breaks the app's remembered settings. If the listing holds only identities made for something else, or none, create a self-signed one, once. It is listed by the same command once created; if the line is missing, check that it was made in the login keychain and that the command is run again in a new shell (the time a new certificate takes to appear has not been measured):

1. Open Keychain Access, then Keychain Access > Certificate Assistant > Create a Certificate.
2. Name it `Notched Development`, choose Identity Type "Self-Signed Root" and Certificate Type "Code Signing", and create it.
3. Check that it is listed:

   ```sh
   security find-identity -v -p codesigning
   ```

   The listing has a numbered line with the certificate's hash and `"Notched Development"` in quotes, and ends with the number of valid identities found.

To remove the certificate and its key later, once neither app is built any more:

```sh
security delete-identity -c "Notched Development"
```

Apps already built stay signed, and the next build needs a certificate again.

### Build NotchFit

Build NotchFit with the certificate's name:

```sh
(cd apps/NotchFit && NOTCHED_SIGN_IDENTITY="Notched Development" sh scripts/build-app.sh)
```

```
built build/NotchFit.app
```

The script refuses to run without `NOTCHED_SIGN_IDENTITY`.

### Build Notched Measure

Notched Measure builds the same way, from `apps/Measure`, and opens as `build/Notched Measure.app`:

```sh
(cd apps/Measure && NOTCHED_SIGN_IDENTITY="Notched Development" sh scripts/build-app.sh)
open "apps/Measure/build/Notched Measure.app"
```

## Display conditions

All three apply to NotchFit and to Notched Measure, in System Settings > Displays:

- **Default display size.** Choose the default resolution, so that one screen pixel sits on one panel pixel. NotchFit refuses a scaled size, because a one-pixel dot would land across two panel pixels and no edge could be judged to the pixel.
- **True Tone off.** True Tone shifts the screen's colours with the room's light, which changes the colour of the dots and of the grey between them.
- **Automatic brightness off.** A brightness that changes during a check changes how visible the housing's edge is.

## This machine

```sh
notched identify
```

```
Built-in Retina Display (1, main): Mac15,13, panel 2880×1864, vendor 1552, product 41045, mode 2880×1864, reported rectangle 156.0×28.0 pt at (642.0, 0.0)
```

Under the display line, each published profile for the Mac is listed with its status, most trusted first. The example Mac, a Mac15,13, has none. On a Mac17,2, the 14-inch MacBook Pro (M5), the published seed is listed as `  profile Mac17,2-3024x1964-hand-fit-2026-11-07: seed (not authoritative)`. `notched report` prints what macOS reports in full, and [Check a Mac](check-a-mac.md#this-mac) describes the fields.

## This notch against its profile

```sh
notched compare Mac17,2-3024x1964-hand-fit-2026-11-07
```

On a Mac17,2 the command reads the Mac's own record and the profile, and prints the difference for each edge: `left`, `top`, `right`, `bottom`, `width`, and `height`. Each is the profile's edge minus the record's, in panel pixels, with x to the right and y down. A positive `right` means the profile reaches further right than the rectangle macOS reports, and a positive `bottom` means it reaches lower. [Recipes](recipes.md#how-does-a-profile-compare-with-what-macos-reports) shows the full output.

On a Mac of another panel the command refuses and exits 2. On the example Mac, a Mac15,13, the profile of the Mac17,2 is refused with:

```
notched: profile Mac17,2-3024x1964-hand-fit-2026-11-07 is for Mac17,2, panel 3024×1964; this display is Mac15,13, panel 2880×1864
```

A difference is expected and is not a fault. The command compares two different things: a rectangle macOS reports in points, and an outline fitted to the housing's real corners, so the two need not agree. The top edge, the bottom edge, and the height can match, because the hand fit starts at the depth macOS reports; the sides and the shape differ, because the rectangle has square corners and a notch's are rounded. Which edges differ, and by how much, depends on the Mac and the profile. The command prints figures, never a verdict, and exits 0 whatever they are, so a script reads the numbers and decides. A profile is a claim about the display, and its `status` says how far to trust it.

## See the outline

Both checks draw on the screen, and neither changes a profile. NotchFit draws a one-pixel dotted outline just outside a fitted edge, so a dot that is hidden is behind the housing. NotchHalo draws a ring 6 to 14 px outside an outline, so the gap between the ring and the housing is 6 px where the outline matches the housing.

Open the NotchFit built above, with seeds going to a temporary folder:

```sh
SEEDS=$(mktemp -d)
open apps/NotchFit/build/NotchFit.app --args --seeds "$SEEDS"
```

It starts at the rectangle macOS reports. Press ← until the dots touch the housing, then judge the fit. Esc asks before closing, and a second Esc closes it without saving. Then draw the ring from the saved seed, or from a published seed with `--allow-seed`:

```sh
swift run -c release --package-path Examples NotchHalo --profiles "$SEEDS" --allow-seed
```

```
seed · hand fit
```

A click or Esc quits. A seed in the real folder, `~/Library/Application Support/Notched/seeds`, is read too, and the newest of equally trusted seeds wins, so it can be the one drawn instead of the one in `$SEEDS`.

![Simulated: the lower left corner of NotchFit's dotted outline at 8 times its size against a fixed black housing. One pixel too big leaves grey between the dots and the housing, snug has the dots touching it, and one pixel too small hides the dots along the side while the bottom row, at the same depth, still shows.](images/notchfit-dots.png)

The picture is simulated, not a photograph. A good fit shows dots touching the housing all the way round, no dot vanishing, and an even gap between the ring and the housing.

| Seen | Means |
| --- | --- |
| A dot is hidden | The outline is too small there |
| Grey shows between the dots and the housing | The outline is too big there |
| The ring's gap is wider on one side | The outline is too big on that side |
| The ring's gap is narrower on one side | The outline is too small on that side |

Both ring pictures are simulated from the synthetic test profile, captioned `seed · hand fit` as this page's command prints, and no measurement stands behind them.

![Simulated: NotchHalo's ring round the lower part of a black housing with an even 6 px gap on every side, under the caption seed · hand fit](images/halo-even.png)

![Simulated: NotchHalo's ring round the same housing's lower part, drawn from an outline moved 4 px to the left, with a wider gap on the left and a narrower one on the right, under the caption seed · hand fit](images/halo-uneven.png)

## Corner stage

The Panel stage of NotchFit sets the four outer corners of the screen against the bezel, after the notch's stages and before Review. Each corner is one circular arc, and its dots are the visible pixels just inside it. Press → or ↓ to grow a corner's radius and ← or ↑ to shrink it, then Return for the next corner:

| Seen | Means |
|---|---|
| A dot is hidden behind the bezel | The arc is too small there: the corner is more rounded than the arc |
| Grey, or nothing lit, between the dots and the bezel | The arc is too large: the corner is squarer than the arc |
| Dots touch the bezel all the way round the corner | The radius fits |

A corner left alone, or shrunk to 0 px, is skipped, and the seed states it as not measured. A seed with at least one corner set is schema 0.5 and lists its corners; a seed with none is as it was. The stage runs on a Mac with a notch and, as the hole fit does, is tested on synthetic shapes only until it has been checked on a real display: [Check a profile](check-a-profile.md) judges its result like any other segment.

![NotchFit's HUD card in the Panel stage, with the top left corner's radius, the four corners' states, and the keys that change them](images/notchfit-panel-corner.png)

## Edge check

The edge check draws a profile over the whole screen, so the notch, the shoulders, the panel's edges, and its corners can be judged at once. From the repository root, with NotchFit built:

```sh
notched check
```

NotchFit opens in check mode on the built-in display at its default size, and draws the most trusted profile for the display: a published one, or a seed in the seeds folder. `--profile` names a file or an id, `--profiles` a folder of profiles, `--checks` the folder a record is saved in, and `--style glow` draws the soft edge. The same options go to the app directly: `open -n apps/NotchFit/build/NotchFit.app --args --check --style glow`. `-n` opens a new copy, so a NotchFit that is already open still gets the options; without it `open` hands them to the running copy, which ignores them.

The line is one pixel wide on the last visible pixel of the panel's edges, corners, and cut-out, white on black, with the profile's id, status, and digest on the screen. [Check a profile](check-a-profile.md) says what each look means. Press Return, then mark each segment: F fits, N does not fit (then G, H, D, or S for a gap, hidden, doubled, or step misfit, or Return for none), space to skip, Backspace to go back. Return in the summary saves a record in `~/Library/Application Support/Notched/checks`, or in the `--checks` folder.

| Seen | Means |
|---|---|
| A card names the display mode and offers Displays settings | A scaled mode: the check is refused, because a one-pixel line across two panel pixels cannot be judged. Choose the default size |
| A card says no profile matches this display | None is published or in the seeds folder for it. Fit one first; nothing is drawn as a profile |
| A dashed corner with a label | The profile does not measure that corner: it is drawn square, and no verdict is asked for it |
| The screen says glow, not for judging | A soft edge cannot be read to the pixel: nothing can be marked, and nothing is saved |

The edge check has not been run on a real display. The hardware checks that remain are listed in [CONTRIBUTING.md](../CONTRIBUTING.md#edge-check-and-corner-stage).

## What these checks cannot show

NotchFit's dots and NotchHalo's ring judge the notch, or the hole, and say nothing about the screen's corners or edges. The corner stage and the edge check do. A visual check is not a measurement: it never changes a profile's status, and a seed stays a seed however well the dots sit. [Measuring](measuring.md) covers what raises a status.

## On a Mac with no profile yet

NotchFit makes the first seed. Unlike the check above, this walkthrough saves into the real seeds folder, `~/Library/Application Support/Notched/seeds`, so that the seed is kept. Open NotchFit without `--seeds`:

```sh
open apps/NotchFit/build/NotchFit.app
```

NotchFit asks once for a handle, which it remembers in its preferences, the domain `com.iamramtin.notched.fit` (Notched Measure keeps its own, `com.iamramtin.notched.measure`); `--args --handle NAME` sets it without asking. To see or forget the remembered handle: `defaults read com.iamramtin.notched.fit handle`, then `defaults delete com.iamramtin.notched.fit handle`. Fit in five stages ([Measuring](measuring.md#the-seed) names them all, including the optional Detail stage opened from Review):

1. **Box.** Press ← until the dots touch the housing on both sides, and ↓ or ↑ for the depth, then Return.
2. **Corners.** Press → or ↑ ↓ until the dots follow the housing round each corner, then Return.
3. **Shoulders.** Press → from 0 px until the dots follow the housing where it meets the top edge, then Return.
4. **Panel.** The panel's four outer corners, one after another: → or ↓ grows a corner's radius until the dots follow the bezel, Return takes the next corner, and a corner left alone is skipped ([Corner stage](#corner-stage)).
5. **Review.** Read the values, the file, and `seed`, then Return to save.

   ![Simulated: NotchFit's review card on a Mac17,2 test display, listing centre, width, depth, corners, shoulders, the file it saves to in the default seeds folder, and the status seed. With `--seeds`, the card names that folder instead](images/notchfit-review.png)

The seed goes to `<model>-<width>x<height>.json` in the seeds folder. A seed already there is kept as `<model>-<width>x<height>.previous.json`, and NotchFit asks before replacing it. To undo, delete the new file, and move `.previous.json` back to its name if a seed was replaced. For a Mac15,13:

```sh
rm ~/Library/Application\ Support/Notched\ Measure/seeds/Mac15,13-2880x1864.json
```

NotchHalo reads that folder by default, so `swift run -c release --package-path Examples NotchHalo --allow-seed` draws the ring from the new seed. Check the file with `notched validate` and `notched show`, then repeat the checks above. The published seed for a Mac17,2 reads like this:

```sh
notched show Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json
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

A hand fit has no measured error, and its status stays `seed`. [Measuring](measuring.md#the-seed) describes the stages and the saved file in full.

## On a Mac with no notch

`notched identify` lists the display without a reported rectangle, and `notched report` prints `reported rectangle: none reported`. NotchFit opens a card titled "No notch on this display" that says macOS reports no safe area at the top of the built-in display, so there is no edge to fit, and closes on Return or Esc. With the lid closed, it shows "No built-in display" instead. NotchHalo prints `NotchHalo: no built-in display with a notch is active` and exits with status 1.
