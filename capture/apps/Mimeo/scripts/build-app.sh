#!/bin/sh
# Builds Mimeo.app, signed with a stable code-signing identity and the Hardened Runtime, with the mimeo command
# line and the mimeo-mcp server inside it at Contents/Helpers, signed with the same identity: the app asks once
# about each, and the grant, keyed to the certificate, then survives rebuilds.
# Never signs ad hoc: macOS keys the Screen Recording grant to the signature, and an ad-hoc signature changes with
# every build. See capture/docs/signing.md.
#   MIMEO_SIGN_IDENTITY="Apple Development: ..." sh scripts/build-app.sh [output.app]
set -eu
cd "$(dirname "$0")/.."
identity=${MIMEO_SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
  echo "MIMEO_SIGN_IDENTITY is not set: name a code-signing identity (security find-identity -v -p codesigning)" >&2
  exit 2
fi
out=${1:-build/Mimeo.app}
swift build -c release --product MimeoApp
bin=$(swift build -c release --show-bin-path)/MimeoApp
rm -rf "$out"
mkdir -p "$out/Contents/MacOS"
cp "$bin" "$out/Contents/MacOS/Mimeo"
cp Resources/Info.plist "$out/Contents/Info.plist"
(cd ../.. && swift build -c release --product mimeo && swift build -c release --product mimeo-mcp)
helpers=$(cd ../.. && swift build -c release --show-bin-path)
mkdir -p "$out/Contents/Helpers"
cp "$helpers/mimeo" "$out/Contents/Helpers/mimeo"
cp "$helpers/mimeo-mcp" "$out/Contents/Helpers/mimeo-mcp"
codesign --force --options runtime --identifier com.iamramtin.mimeo.cli --sign "$identity" \
  "$out/Contents/Helpers/mimeo"
codesign --force --options runtime --identifier com.iamramtin.mimeo.mcp --sign "$identity" \
  "$out/Contents/Helpers/mimeo-mcp"
codesign --force --options runtime --sign "$identity" "$out"
codesign --verify --strict --verbose=1 "$out"
echo "built $out"
echo "command line: $out/Contents/Helpers/mimeo (link it onto PATH, for example into ~/.local/bin)"
echo "MCP server: $out/Contents/Helpers/mimeo-mcp"
