#!/bin/sh
# Builds Notched.app, signed with a stable code-signing identity and the Hardened Runtime, with the notched command
# line and the notched-mcp server inside it at Contents/Helpers, signed with the same identity: the app trusts the
# command line without a grant, and asks once for the MCP server, whose grant then survives rebuilds.
# Never signs ad hoc: macOS keys the Screen Recording grant to the signature, and an ad-hoc signature changes with
# every build. See capture/docs/signing.md.
#   NOTCHED_SIGN_IDENTITY="Apple Development: ..." sh scripts/build-app.sh [output.app]
set -eu
cd "$(dirname "$0")/.."
identity=${NOTCHED_SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
  echo "NOTCHED_SIGN_IDENTITY is not set: name a code-signing identity (security find-identity -v -p codesigning)" >&2
  exit 2
fi
out=${1:-build/Notched.app}
swift build -c release --product NotchedApp
bin=$(swift build -c release --show-bin-path)/NotchedApp
rm -rf "$out"
mkdir -p "$out/Contents/MacOS"
cp "$bin" "$out/Contents/MacOS/Notched"
cp Resources/Info.plist "$out/Contents/Info.plist"
(cd ../.. && swift build -c release --product notched && swift build -c release --product notched-mcp)
helpers=$(cd ../.. && swift build -c release --show-bin-path)
mkdir -p "$out/Contents/Helpers"
cp "$helpers/notched" "$out/Contents/Helpers/notched"
cp "$helpers/notched-mcp" "$out/Contents/Helpers/notched-mcp"
codesign --force --options runtime --identifier com.iamramtin.notched.cli --sign "$identity" \
  "$out/Contents/Helpers/notched"
codesign --force --options runtime --identifier com.iamramtin.notched.mcp --sign "$identity" \
  "$out/Contents/Helpers/notched-mcp"
codesign --force --options runtime --sign "$identity" "$out"
codesign --verify --strict --verbose=1 "$out"
echo "built $out"
echo "command line: $out/Contents/Helpers/notched (link it onto PATH, for example into ~/.local/bin)"
echo "MCP server: $out/Contents/Helpers/notched-mcp"
