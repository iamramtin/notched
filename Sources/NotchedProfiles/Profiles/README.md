# Profiles

For contributors who add a published profile and readers of what ships. These are the published display cut-out profiles, one JSON file per profile, released under CC0-1.0 (see `../../../LICENSE-DATA`). The `NotchedProfiles` module ships every `.json` file in this folder as `BundledProfiles`, and `Notch.builtIn()` reads them.

No measured profile is published yet. One hand-fit seed is: `Mac17,2-3024x1964-hand-fit-2026-11-07.json`, for the maintainer's 14-inch MacBook Pro (M5), made with NotchFit.

- Every profile here has status `seed` or better and passes `notched validate`. The tests check both.
- A seed is published only as a stand-in for a display with no measured profile. `Notch.builtIn()` ignores it unless the caller passes `allowSeed: true`, and its status stays `seed`, so nothing presents it as the real outline.
- A seed holds for one unit. Another unit of the same model can differ by about a pixel.
- Published profiles are immutable. A new measurement is a new profile.
- Notched Measure and NotchFit keep their working seeds in their own folder (see `../../../docs/measuring.md`); `profiles/local/` at the repository's root is an optional place to copy one, and version control ignores it.

[`docs/contributing-profiles.md`](../../../docs/contributing-profiles.md) covers making and adding a profile or a record.
