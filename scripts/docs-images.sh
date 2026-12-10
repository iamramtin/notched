#!/bin/sh
# Writes every picture under docs/images/ (or the folder given as the first argument), on macOS.
#   NotchFit and NotchHalo screens: offscreen renders from their views, in tests that write only when
#     NOTCHED_DOC_IMAGES names a folder. Nothing is shown on screen, so no Screen Recording is needed.
#   Command output: notched on the synthetic vectors, then cropped or reduced with sips.
# The same Mac and macOS give the same bytes on every run; another macOS build can rasterise text differently.
# Builds with swift (release for the command line and the examples, debug for the NotchFit app package).
# Usage: sh scripts/docs-images.sh [OUT]
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$root/docs/images}
work=$(mktemp -d "${TMPDIR:-/tmp}/notched-doc-images.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM
cd "$root"

swift build -c release --product notched
notched=$root/.build/release/notched

# the screens, rendered offscreen
NOTCHED_DOC_IMAGES=$work/screens swift test --package-path apps/NotchFit --filter DocImageTests
NOTCHED_DOC_IMAGES=$work/screens swift test --package-path Examples -c release --filter HaloDocImageTests

# the outline of a hole, with its offset and fitted circle, as SVG
"$notched" design vectors/schema-0.4/profile-synthetic-hole.json --offsets 4 --fit --svg "$work/hole-fit.svg" >/dev/null

# the synthetic seed's coverage on its panel, cropped to 400 x 96 px round the notch (x 1312, y 0), 1 px to a pixel
"$notched" export vectors/profile-synthetic-seed.json --format coverage-png --out "$work/coverage-full.png" >/dev/null
sips -c 96 400 --cropOffset 0 1312 "$work/coverage-full.png" --out "$work/coverage-seed.png" >/dev/null

# the edge-integration target of a session that starts from the synthetic seed, reduced to 1024 px wide
cp vectors/profile-synthetic-seed.json "$work/start.profile.json"
cat >"$work/session.json" <<'JSON'
{
  "method": "edge-integration",
  "id": null,
  "scope": "device",
  "contributor": "handle",
  "date": "2026-11-03",
  "key": {"modelIdentifier": "Test1,1", "panelWidth": 3024, "panelHeight": 1964, "displayVendor": 1552, "displayProduct": 41227},
  "fingerprint": {"reportedNotch": {"x": 664, "y": 0, "width": 184, "height": 32}, "scale": 2},
  "start": "start.profile.json",
  "target": {"margin": 24, "gap": 24, "perSide": 4, "fiducialSide": 8},
  "photos": ["edge-1.tiff", "edge-2.tiff", "edge-3.tiff"]
}
JSON
"$notched" target "$work/session.json" --out "$work/target" >/dev/null
sips -Z 1024 "$work/target/edge.png" --out "$work/camera-target.png" >/dev/null

mkdir -p "$out"
for name in notchfit-hud.png notchfit-corners.png notchfit-detail.png notchfit-review.png notchfit-dots.png \
  notchfit-panel-corner.png check-fit.png check-gap.png check-hidden.png check-doubled.png check-step.png \
  halo-even.png halo-uneven.png; do
  cp "$work/screens/$name" "$out/$name"
done
cp "$work/hole-fit.svg" "$work/coverage-seed.png" "$work/camera-target.png" "$out/"
echo "wrote $(ls "$out" | wc -l | tr -d ' ') files in $out"
