# Manual checklist

Continuous integration builds every target, tests included, on Linux and macOS, but runs no tests. Run the suite locally, and the hardware checks on a Mac with a notch.

## Test suite

Run on macOS and in the `swift:6.0` container. Release builds run the synthetic measurement tests about 100 times faster than debug builds.

```sh
cd atlas
swift test -c release
docker run --rm -v "$PWD":/src:ro swift:6.0 bash -c 'cp -r /src /tmp/a && cd /tmp/a && rm -rf .build && swift test -c release'
```

Expected: every test passes on both. Four tests are skipped unless `NOTCHATLAS_SHOT_MASK` is set (see below).

## Hardware checks

| Check | Command | Expected |
| --- | --- | --- |
| Display identification needs no permission | Revoke Screen Recording for the terminal, then `notchatlas identify --json` | Exit 0; the built-in display with `modelIdentifier`, the native panel size, `"native": true` at the default mode, and a `reportedNotch` with `y` 0 |
| Identification in a scaled mode | Choose another size in System Settings > Displays, then `notchatlas identify --json` | The same `key`; `mode` shows the new framebuffer size and `"native": false` |
| External display | Connect one, then `notchatlas identify` | A second entry with `modelIdentifier` `external` and no `reportedNotch` |
| 16-bit TIFF from a camera | Convert a RAW photo to 16-bit TIFF, reduce a session with it | The photo is read, or refused with a `file` error naming the problem |
| JPEG refused | List a camera JPEG in a session's `photos`, then `notchatlas reduce` | Exit 1, error `file`, message naming tone curves |
| Shot mask checks | `NOTCHATLAS_SHOT_MASK=<path to a Shot mask file> swift test -c release --filter savedM` | The four mask tests run and pass on the Mac the mask was made for |

UNVERIFIED: any reduction of real photographs. The synthetic tests check the algorithms against their own forward model only.
