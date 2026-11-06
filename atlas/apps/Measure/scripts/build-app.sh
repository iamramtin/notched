#!/bin/sh
# Builds Notched Measure.app, signed with a stable code-signing identity and the Hardened Runtime. Never signs ad
# hoc: a stable identity keeps macOS's per-app settings across rebuilds. See atlas/docs/signing.md.
#   NOTCHED_SIGN_IDENTITY="Apple Development: ..." sh scripts/build-app.sh [output.app]
set -eu
cd "$(dirname "$0")/.."
identity=${NOTCHED_SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
  echo "NOTCHED_SIGN_IDENTITY is not set: name a code-signing identity (security find-identity -v -p codesigning)" >&2
  exit 2
fi
out=${1:-build/Notched Measure.app}
swift build -c release --product NotchedMeasure
bin=$(swift build -c release --show-bin-path)/NotchedMeasure
rm -rf "$out"
mkdir -p "$out/Contents/MacOS"
cp "$bin" "$out/Contents/MacOS/NotchedMeasure"
cp Resources/Info.plist "$out/Contents/Info.plist"
codesign --force --options runtime --sign "$identity" "$out"
codesign --verify --strict --verbose=1 "$out"
echo "built $out"
