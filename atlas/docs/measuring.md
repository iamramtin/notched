# Measuring a cut-out

NotchAtlas Measure measures the notch on a Mac's built-in display with no camera: the observer judges stimuli on the panel itself, about 2,240 times in a session of about an hour, and the app reduces those judgements to a profile with stated bounds.

What a profile made this way says, and does not say, is set out under [Claims](#claims).

## Before a session

- **Room.** Dark, with no lamp reflected in the screen.
- **Display.** The built-in display at its default size (System Settings > Displays), so each screen pixel sits on one panel pixel. True Tone and automatic brightness off. Brightness fixed for the session.
- **Posture.** About 50 cm from the screen, one eye open, the other closed or covered, the same eye for the whole session.
- **Glass.** The app asks once whether the display has glossy or nano-texture glass. Reflection alignment needs glossy glass.

Build and open the app (see `apps/Measure/scripts/build-app.sh` and [signing](signing.md)), enter a handle, and choose the glass.

## The seed

A session starts from a seed: a contour within about a pixel of the edge everywhere. The probe makes one: it lights one pixel at a time beside the notch and asks whether any of it shows (Y or → for yes, N or ← for no, U to undo, Return to save). It takes about 200 questions. A Shot mask file can start the probe instead of the reported rectangle, or serve as the seed directly.

A seed is never presented as the outline. If the seed is too far from the edge somewhere, the session reports those points as out of range and leaves them out; plan the next session from the result.

## A session

The session runs in six blocks of about 10 minutes, each covering one region of the notch. Before each block:

1. The screen goes dark and shows a ring where the block's points are.
2. Close one eye and move the head until the open eye's reflection sits inside the ring. The line of sight is then square to the glass there.
3. Press Return.

With nano-texture glass there is no reflection; place the head at a fixed, measured position instead, and the app widens every interval by the parallax that position could carry.

Each trial shows one stimulus until it is answered:

| Stimulus | Question | Keys |
| --- | --- | --- |
| Two vertical edges, one below the other | Is the lower edge left or right of the edge above it? | ← → |
| Two horizontal edges, one beside the notch | Is the edge beside the notch above or below the notch's bottom edge? | ↑ ↓ |
| Two dots on grey | Is the outer dot or the inner dot brighter? | ↑ outer, ↓ inner |

Space means "can't tell". It is recorded, kept out of the fit, and counted towards the block's lapse rate, so use it rather than guessing. P or Esc pauses at any time; resuming asks for alignment again. Every answer is saved as it is given.

Between blocks the app shows the current estimate: the contour, each point's 95% interval, and the rectangle macOS reports. Rest the eyes before continuing.

Some trials are calibration: the same tasks against a black shape drawn away from the notch, whose edge the app knows. They measure the observer's own bias and precision on this screen that day, and the reduction removes the bias.

## The report

The Report tab reduces one session, or sessions from different days together, and shows:

- the status: `measured` from one session; `corroborated` from sessions on two or more days whose two tasks agree on the straight edges, by an observer whose calibration allows it;
- the width and the centre, separately: a sideways head offset moves both sides of the notch the same way, so width is more reliable than position;
- each segment's 95% bound;
- the calibration results and every check, with whether it passed.

Export the profile, and the trial logs as its evidence. The logs are text and hold no personal data beyond the handle.

| Check | Fails when | Effect |
| --- | --- | --- |
| `matching-bias` | Calibration shows matching off by more than 0.1 in visible fraction | No profile: dimming or the transfer curve needs fixing before corner data counts |
| `matching-transfer` | Matching against known fractions is not linear | No profile |
| `simple-curve` | The contour crosses itself | No profile |
| `vernier-precision` | Calibration spread above 0.3 px | The profile cannot help corroborate; practise and repeat |
| `fatigue` | A block's lapse rate above 0.1; blocks above 0.15 are left out | The profile cannot help corroborate |
| `task-agreement` | Vernier and matching disagree on the straight edges (χ², p < 0.05) | No corroboration |
| `range` | A point's edge lies beyond its stimulus | The point is left out |
| `monotonic`, `reported-rectangle` | The insets shrink going down; the contour is more than 1 pt from the reported rectangle | Reported for review |

## Claims

A profile measured this way states "Instrument verification: none (observer method)". It claims:

- the outline at normal incidence, with each segment's 95% bound from the session's own statistics and the observer's calibration;
- the width apart from the position, the width being the more reliable.

It cannot claim:

- that the outline matches the housing in millimetres, or any accuracy traceable to an instrument;
- anything about viewing from a normal head position: the outline is defined square to the glass, and at other angles the edge appears moved by the unmeasured parallax.
