# Notched: the target

This page records what Notched becomes on the way to 1.0, using the approach Mimeo's [target](https://github.com/iamramtin/mimeo/tree/main/docs/product) takes, scaled to a library and a data set. The owner approved the direction on 2026-12-06. Each change listed here still lands through its own issue and PR.

## The end goal

Notched is the geometry source for the top edge of a Mac's display: whether it has a cut-out, the cut-out's real outline and shape, and the panel's rounded corners. Each answer carries a stated error and says how far it can be trusted. Apps such as Mimeo and tosh ask Notched instead of trusting the rectangle macOS reports.

The notch is today's cut-out, not the only one. Reports point to OLED MacBook Pros replacing the notch with a hole-punch or island-style cut-out. Notched Macs from 2021 to 2025 will stay in use for years, and every Mac has rounded corners that macOS doesn't describe. So Notched widens from "the notch" to "cut-outs and corners". The schema already has the kinds `notch`, `hole`, and `none` ([definition](../definition.md#cut-out-kind)).

## Rules carried over from Mimeo

1. **Stands alone, cut-out optional.** A Mac with no cut-out gets a proper answer: `cutout: none`, with its source. It is never treated as a failure or a fallback.
2. **Four ways in, one name.** Every operation has the same name and the same JSON in the Swift API, the CLI (`--json`), and the MCP server. The profile files are the fifth way in, through their schema.
3. **Local only.** No network, and no Screen Recording permission for the library.
4. **Measured, never guessed.** Every outline states its trust (`systemReported`, `seed`, `measured`) and its error. This rule is Notched's own and stays first.

## Not carried over

- **No capture UI or history.** Notched is read by apps, and people seldom open it. Its only screens are NotchFit (hand fit) and Notched Measure (the observer method).
- **Measurement stays in Notched's tools.** A screenshot holds the framebuffer, which extends under the cut-out, so it can't show the outline. Measuring needs the physical methods that NotchFit and Measure provide. Mimeo only uses the result.

## Plan

Four issues already exist for this. Four more cover the rest.

| Issue | What | Milestone | Level |
| --- | --- | --- | --- |
| #81 | Decision: the scope is cut-outs and corners. This page is its docs PR | — | owner |
| #40 | Schema 0.5 adds the panel's rounded corners, and a `none` profile becomes valid | 0.5.0 | supervised |
| #82 | No cut-out is an answer with its source, not a fallback | 0.5.0 | supervised |
| #83 | Same names and JSON across Swift, CLI and MCP | 1.0 | supervised |
| #84 | Turn a seed into a measured profile. See the note below | 1.0 | supervised |
| N1 | Name the cut-out API for any cut-out before `ScreenShape` is first tagged | 0.5.0 | supervised |
| N5 | Handle a top-edge hole and an interior hole in every tool | 0.6.0 | supervised |
| N6 | NotchFit and Notched Measure in Mimeo's look | 0.6.0 | supervised, stills |
| N7 | Audit Notched against this target, and reframe the README for cut-outs | 1.0 | supervised |

**Two corrections to the existing issues:**
- **#82.** Schema 0.4 already has the kinds `notch`, `hole` and `none`, so no new kind is needed. The change is letting `none` through validation, which #40 also plans.
- **#84.** A capture can't measure a cut-out, because the framebuffer runs under it. A seed becomes measured only through the physical methods in [measuring](../measuring.md): photos, or the observer method in Notched Measure. #84 should drive that flow, with Mimeo only reading the result.

- **N1. Done when:**
  - `ScreenShape`'s `notchOutline`, `notchRingOutline`, `notchRect` and `notchLayer` are named `cutoutOutline`, `cutoutRingOutline`, `cutoutRect` and `cutoutLayer`;
  - the docs, DocC and examples use the new names;
  - since `ScreenShape` has not shipped in a tag, no deprecated aliases are kept;
  - tosh and Mimeo are told the new names in their issues for following Notched 0.5.0.
- **N5. Done when:**
  - synthetic vectors cover a stadium on the top edge (island-style) and an interior circle (hole-punch);
  - every row of [Shapes each tool handles](../definition.md#shapes-each-tool-handles) says yes for both, or states the reason it can't;
  - the Measure probe handles a top-edge hole;
  - `ScreenShape` masks and screenshots are tested for each.
- **N6. Done when:**
  - NotchFit and Measure use Mimeo's tokens and card style (Mimeo `docs/product/README.md#look`): HUD surface, paper, amber, 28 pt buttons, keycaps beside actions, and no three-dot buttons;
  - the PR shows before and after stills at 2x, and the owner checks them.
- **N7. Done when:**
  - the README's opening describes cut-outs and corners, and the status line and coverage are current;
  - every rule above is checked: a run on a Mac with no cut-out, the #83 test, a network-blocked test run, and a trust label on every result;
  - `docs/verdicts/target-1.0.md` records each rule as holds or differs, and nothing marked "differs" is left without an issue.
