# Reviewing profiles and records

For a reviewer of a pull request that adds a profile or a reported record: the checks to make before it is merged. Reduction is deterministic, so a reviewer reduces the evidence again and compares digests instead of trusting the submitted file. How a contributor makes and submits each kind is in [`contributing-profiles.md`](contributing-profiles.md).

Run each check from the repository root with `notched` built and on the `PATH` ([README](../README.md#install)). FILE is the submitted profile or record.

Checks 7 and 8 need the checkout. With a `notched` from a release archive, check 7 reads the published profiles from `Notched_NotchedProfiles.bundle/Profiles` beside the executable instead of `Sources/NotchedProfiles/Profiles`, which does not exist there and gives exit 1 with `cannot read`; the bundle's `Profiles` folder also holds a `README.md`, which `release-assets` ignores.

1. **Validate.**

   ```sh
   notched validate FILE
   ```

   Expected: exit 0, and `valid, status STATUS` for a profile or `valid record, ID` for a record. Anything else means the file fails its schema or a semantic rule, including the digest; the output names the rule.

2. **Private fields.** The schema allows almost no free text, so most private fields cannot be written. Check the rest:

   ```sh
   grep -n -E '@|/Users/|/home/|~/' FILE
   ```

   Expected: no output. Read the `contributor` and observer `handle` values: each is a handle, not a real name. For an observer profile, read each `vernierCalibration` item's `configuration`: it is the one schema string with no fixed pattern, and it holds the tool's own names only. A host name, user name, serial number, or path anywhere fails the review.

3. **Reduce again.** A profile only. Ask the contributor for the evidence. An observer profile: the trial logs as a zip; with a panel description, `panel.json` and the macro photo its `photoDigest` names. A camera profile: the session file, the start profile the session file names in `start`, and the photos, kept together as the session file names them. Photos go by a link. Use the version listed after the log's tool version in `measurements[].version`, the reducing library's (with one version listed, that one): a release binary of that version, or a build of its tag.

   ```sh
   notched reduce LOG.jsonl --panel panel.json --out again.json
   cmp again.json FILE
   ```

   No sample evidence ships with Notched, so this check cannot be rehearsed from `vectors/`: it has no trial log, panel description, session file, or photo.

   For a camera profile, `notched reduce session.json --out again.json`; the start profile is read from the path in the session file's `start`, relative to the session file. With the same tool version, `cmp` prints nothing. With another version, `evidenceDigest` must still equal the submitted one; `digest` may differ, and the review states the version used. A mismatch of `evidenceDigest` means the evidence is not the evidence of the profile. For a panel description, `shasum -a 256 photo` equals the `panel.subpixelLayout.photoDigest` of the profile; the photo shows the stripe order the layout names.

4. **Provenance.** The key equals the contributor's `notched identify` output. The method matches the kind of evidence. The measurement dates equal the dates of the logs or photos, and the contributor equals the logs' handle. The status matches the rung: above `seed` by an observer method needs a photo-verified panel description, `corroborated` needs two dates or both camera methods, `validated` needs `instrumentVerification` `artefact`. A seed is accepted only for a key that has no measured profile.

5. **Records.** The validation in check 1 is the whole check: a record cannot be produced again without the contributor's Mac. Also check that `libraryVersion` is a released version, that the file is named `<id>.json`, that no other file holds the same `id`, and that nothing in the pull request changes a profile's status because of the record.

6. **Coverage.** The committed table is the command's output:

   ```sh
   notched coverage --markdown --records records | diff - docs/coverage.md
   ```

   Expected: no output.

7. **Release assets.** The published profiles still build into release files. The folder after `--out` must not exist or be empty:

   ```sh
   notched release-assets --out "$(mktemp -d)/assets" --profiles Sources/NotchedProfiles/Profiles
   ```

   Expected: exit 0. From a release archive, pass `--profiles` the path of `Notched_NotchedProfiles.bundle/Profiles` instead.

8. **Immutability.** Only additions touch published data:

   ```sh
   git diff --name-status origin/main...HEAD -- Sources/NotchedProfiles/Profiles records
   ```

   Expected: every line starts with `A`. A line starting with `M`, `D`, or `R` edits or removes a published file; a new measurement is a new file. The `README.md` files in the two folders are the exception.

9. **Tests.** The continuous integration run is green: the bundled profiles are valid and seed or better, and the coverage table matches.

Evidence is never committed. A reviewer who asked for it deletes the copy once the review is done.
