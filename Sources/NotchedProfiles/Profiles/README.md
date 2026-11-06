# Profiles

Published display cut-out profiles, one JSON file per profile, released under CC0-1.0 (see `../../../LICENSE-DATA`). The `NotchedProfiles` module ships every `.json` file in this folder as `BundledProfiles`, and `Notch.builtIn()` reads them.

No profiles are published yet.

- Every profile here has status `measured`, `corroborated`, or `validated`, and passes `notched validate`. The tests check both.
- Published profiles are immutable. A new measurement is a new profile.
- Seeds are never published. Notched Measure keeps the seeds it makes in its own folder (see `../../../docs/measuring.md`); `profiles/local/` at the repository's root is an optional place to copy one, and version control ignores it.

[`docs/contributing-profiles.md`](../../../docs/contributing-profiles.md) covers making and adding a profile.
