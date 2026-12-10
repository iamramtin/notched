# Check a profile on your Mac

For anyone who wants to know whether a profile's outline fits this Mac's real screen. The check draws the profile over the whole screen, a person judges each segment, and the verdicts are saved as a record. A check is an opinion, never a measurement: it never changes a profile's status.

```sh
notched check
```

The command opens NotchFit's check mode on the built-in display. NotchFit.app must be built first ([`checking.md`](checking.md#build-notchfit)), with the display conditions of that page: default size, True Tone off, automatic brightness off.

## What is drawn

A one-pixel line on the last visible pixels of the whole screen: the panel's edges, its four corners, and the cut-out (a notch, or a ring round a hole). The line sits on the visible side of the profile's outline, and a pixel the housing hides drops out, as [`definition.md`](definition.md) defines the outline. A profile that matches the screen therefore shows one line that touches the housing or bezel everywhere.

The screen names the profile's id, its status, and its digest, so a record is tied to the exact profile drawn.

- **Crisp** is for judging: a hairline, one pixel wide.
- **Glow** is for showing and not for judging: a soft edge that cannot be read to the pixel. A glow check marks no segment.
- **Unmeasured corners** are drawn dashed and named. A dashed corner is the display's, not the profile's, and a verdict on it says nothing about the profile.
- **Scaled display modes** are refused, or drawn with a warning that names the mode. A one-pixel line across two panel pixels cannot be judged. Set the default size in System Settings > Displays.

## What fitting looks like

![Simulated: the check line on a synthetic display, one continuous line round the panel edge, the corners, and the cut-out, with the cut-out meeting the top edge without a jog](images/check-fit.png)

- One continuous line, with no break.
- No unlit pixels between the line and the housing.
- No doubled line: one bright pixel row or column, not two dim ones.
- No step where the cut-out meets the top edge.

## What a misfit means

| Seen | Recorded as | The profile | Change |
| --- | --- | --- | --- |
| Unlit visible pixels between the line and the housing edge | `gap` | Hides too much: the cut-out or corner is drawn too large, or the panel edge is inset | Shrink the profile's edge |
| The line is missing, or partly under the housing | `hidden` | Hides too little: the outline lies inside the real housing, so the line falls on hidden pixels | Grow the profile's edge |
| Two parallel half-bright lines side by side | `doubled` | The edge sits at a fractional pixel position, so coverage splits across two rows or columns | Move the edge by the fraction |
| The line jumps sideways by about a pixel or more | `step` | The shoulder and the top edge disagree where the cut-out meets the top edge, or along a shoulder | Align the shoulder and top-edge heights |

![Simulated: a gap, with a strip of unlit pixels between the line and the housing](images/check-gap.png)

![Simulated: a doubled line, two half-bright parallel lines where one bright line should be](images/check-doubled.png)

![Simulated: a step, the line jumping sideways where the cut-out meets the top edge](images/check-step.png)

The pictures are simulated, not photographs.

## Marking and saving

Each segment is marked fits or does not fit, and a segment that does not fit also gets one misfit from the table:

- the top edge
- each shoulder
- each side of the cut-out, and its bottom
- each corner

A segment not looked at stays not checked. The corner hand fit is a stage in NotchFit ([`measuring.md`](measuring.md#the-seed)); the check judges its result like any other segment.

The verdicts are saved as a visual-check record beside the profile, in the `checks` folder next to `seeds`, named `<profile-id>.<date>.<handle>.check.json`. The record holds the display, the mode, the OS build, the handle, the date, the style, and the profile's id and digest. Its schema is [`schema/visual-check.schema.json`](../schema/visual-check.schema.json), and [`definition.md`](definition.md#visual-check) lists each field. A record never changes a profile's status: a seed stays a seed however well the line sits. [Measuring](measuring.md) covers what raises a status.
