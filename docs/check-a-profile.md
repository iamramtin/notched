# Check a profile on this Mac

For anyone who wants to know whether a profile's outline fits this Mac's real screen. The check draws the profile over the whole screen, a person judges each segment, and the verdicts are saved as a record. A check is an opinion, never a measurement: it never changes a profile's status.

```sh
notched check
```

The command opens NotchFit's check mode on the built-in display, with `open -n -a NotchFit.app --args --check`. NotchFit.app must be built first ([`checking.md`](checking.md#build-notchfit)), with the display conditions of that page: default size, True Tone off, automatic brightness off. Without it the command exits 1 and prints the build command. The options are passed through: `--profile` (a file or an id), `--profiles` (a folder of profiles), `--checks` (the folder a record is saved in), and `--style crisp` or `glow`.

The profile is the most trusted one for the built-in display among the published profiles, the seeds folder, and `--profiles`; a seed made with NotchFit, corners included, is drawn like any other. When none matches the display, a card says so and nothing is drawn as a profile.

## What is drawn

A one-pixel line on the last visible pixels of the whole screen: the panel's edges, its four corners, and the cut-out (a notch, or a ring round a hole). The line sits on the visible side of the profile's outline, and a pixel the housing hides drops out, as [`definition.md`](definition.md) defines the outline. A profile that matches the screen therefore shows one line that touches the housing or bezel everywhere.

The screen names the profile's id, its status, and its digest, so a record is tied to the exact profile drawn.

- **Crisp** is for judging: a hairline, one pixel wide.
- **Glow** is for showing and not for judging: a soft edge that cannot be read to the pixel. The screen says so, and a glow check marks no segment and saves no record.
- **Unmeasured corners** are drawn dashed and named. A dashed corner is the display's, not the profile's, and a verdict on it says nothing about the profile.
- **Scaled display modes** are refused: a card names the mode and offers Displays settings, and no line is drawn. A one-pixel line across two panel pixels cannot be judged. Set the default size in System Settings > Displays.

## What fitting looks like

![Simulated: the check line on a synthetic display, one continuous line round the panel edge, the corners, and the cut-out, with the cut-out meeting the top edge without a jog](images/check-fit.png)

- One continuous line, with no break.
- No unlit pixels between the line and the housing.
- No doubled line: no second, separate line with a dark row between it and the first. The line is as thin as the panel allows: where an edge falls between pixels it lights two neighbouring rows or columns, one brighter than the other, and that is a fit.
- No step where the cut-out meets the top edge.

## What a misfit means

| Seen | Recorded as | The profile | Change |
| --- | --- | --- | --- |
| Unlit visible pixels between the line and the housing edge | `gap` | Hides too much: the cut-out or corner is drawn too large, or the panel edge is inset | Shrink the profile's edge |
| The line is missing, or partly under the housing | `hidden` | Hides too little: the outline lies inside the real housing, so the line falls on hidden pixels | Grow the profile's edge |
| Two separate lines with a dark row between them | `doubled` | The profile's edge doubles back, or runs 2 px or more from the housing in two places, so it draws two lines where the housing has one edge | Remove the second edge, or move both onto the housing |
| The line jumps sideways by about a pixel or more | `step` | The shoulder and the top edge disagree where the cut-out meets the top edge, or along a shoulder | Align the shoulder and top-edge heights |

![Simulated: a gap, with a strip of unlit pixels between the line and the housing](images/check-gap.png)

![Simulated: a hidden line, the line missing along the side and the bottom of the cut-out because it lies under the housing](images/check-hidden.png)

![Simulated: a doubled line, two separate parallel lines with a dark row between them where one line should be](images/check-doubled.png)

![Simulated: a step, the line jumping sideways where the cut-out meets the top edge](images/check-step.png)

A brightness split across two neighbouring rows or columns at a fractional edge is normal: the two rows are unequal, with no dark row between them, and it is marked as fitting.

The pictures are simulated, not photographs: each is the edge line of a synthetic profile over a simulated housing, cropped round the notch's lower left corner and enlarged six times, and no display stands behind them. The doubled picture draws two outlines of the notch 3 px apart, as a profile that doubles back would, since one app line follows one outline.

## Marking and saving

Press Return to start. Each segment is marked in turn, in gold on the screen: F for fits, or N for does not fit, then one misfit from the table (G gap, H hidden, D doubled, S step) or Return to name none. Space skips a segment, and Backspace goes one step back. The segments are:

- the top edge
- each shoulder
- each side of the cut-out, and its bottom, or the ring round a hole
- each corner the profile measures

A corner the profile does not measure is not offered. A segment skipped stays not checked. A summary lists every mark before Return saves the record; Esc asks, and a second Esc closes with nothing saved. The corner hand fit is a stage in NotchFit ([`measuring.md`](measuring.md#the-seed), [`checking.md`](checking.md#corner-stage)); the check judges its result like any other segment.

The verdicts are saved as a visual-check record beside the profile, in the `checks` folder next to `seeds` (`~/Library/Application Support/Notched/checks`, or the `--checks` folder), named `<profile-id>.<date>.<handle>.check.json`. A record is never replaced: when the name is in use, a number goes before `.check.json` (`<profile-id>.<date>.<handle>.2.check.json`, then `.3`), so every earlier record stays. The record holds the display, the mode, the OS build, the handle, the date, the style, and the profile's id and digest. Its schema is [`schema/visual-check.schema.json`](../schema/visual-check.schema.json), and [`definition.md`](definition.md#visual-check) lists each field. A record never changes a profile's status: a seed stays a seed however well the line sits. [Measuring](measuring.md) covers what raises a status.
