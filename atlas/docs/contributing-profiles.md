# Contributing profiles

A profile is published when it reaches status `measured` or better and passes `notchatlas validate`. Profiles and test vectors are released under CC0-1.0.

## What a profile may contain

- The display's model identifier, panel size, and display vendor and product numbers, as `notchatlas identify` reports them.
- The contour, coverage, errors, and parallax that reduction produced.
- Measurements: method, tool version, date, and a contributor handle.
- An evidence digest: a SHA-256 over the evidence files' own digests and the session's parameters.

A profile never contains a serial number, a host name, a file path, a real name, or an email address. `notchatlas reduce` records evidence by digest only. Keep the evidence itself outside the repository.

## Make a profile

1. Run `notchatlas identify` on the Mac and note the key of the display to measure.
2. Photograph the measurement target from a tripod, square to the panel, with focus and exposure locked and the white field below clipping.
3. Convert the photos to 16-bit linear TIFF, or to PFM. JPEG and HEIC are refused because their tone curves and compression move edges.
4. Write a session file beside the photos. Paths in it are relative to it:

   ```json
   {
     "method": "edge-integration",
     "id": null,
     "scope": "device",
     "contributor": "handle",
     "date": "2026-11-03",
     "key": {"modelIdentifier": "Mac17,2", "panelWidth": 3024, "panelHeight": 1964, "displayVendor": 1552, "displayProduct": 41052},
     "fingerprint": {"reportedNotch": {"x": 665, "y": 0, "width": 185, "height": 32}, "scale": 2},
     "start": "start.profile.json",
     "target": {"margin": 24, "gap": 24, "perSide": 4, "fiducialSide": 8},
     "photos": ["edge-1.tiff", "edge-2.tiff", "edge-3.tiff"]
   }
   ```

   `start` names a profile of any status whose contour lies within a few pixels of the edge, such as a seed from the panel probe. `id` null derives one from the key and the evidence digest. For photometry, set `method` to `photometry` and add `phases` (one `{"dx", "dy", "photo"}` entry per grid phase), `dark`, and `photometry` (`{"pitch": 4, "margin": 12, "referenceClearance": 3}`). Keep one photo of the edge target from the same camera position in `photos`, for the homography.

5. Reduce and validate:

   ```sh
   notchatlas reduce session.json --out profile.json --json
   notchatlas validate profile.json
   ```

   ```
   profile.json: valid, status measured
   ```

6. Place the profile in `profiles/` and open a pull request with the command lines used. Never commit the evidence.

Reduction is deterministic: the same evidence, session, and tool version give byte-identical profiles, whatever order the photos are listed in. A reviewer can re-run it from the evidence to check a profile.

## Seed profiles

A seed may stay on one machine under `profiles/local/`, which version control ignores. Seeds are never published.
