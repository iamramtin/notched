#!/bin/sh
# Usage: check-release-version.sh <tag> [rev]
# Compares <tag> with Notched.version as committed at <rev> (default HEAD), and with the CFBundleShortVersionString of
# apps/Measure/Resources/Info.plist and apps/NotchFit/Resources/Info.plist at the same rev.
# The repository is the current directory's, or NOTCHED_REPO when set, so the script also runs piped to sh.
# Exit 0 when all are equal, 1 when any differs, 2 on bad usage or an unreadable rev, file, or version line.
set -u

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "usage: check-release-version.sh <tag> [rev]" >&2
  exit 2
fi
tag=$1
rev=${2:-HEAD}

if [ -n "${NOTCHED_REPO:-}" ]; then
  repo=$NOTCHED_REPO
elif ! repo=$(git rev-parse --show-toplevel 2>/dev/null); then
  echo "check-release-version: not inside a git repository" >&2
  exit 2
fi

# plist_version <path>: prints CFBundleShortVersionString of <path> at $rev. Exit 2 when unreadable or absent.
plist_version() {
  if ! text=$(git -C "$repo" show "$rev:$1" 2>/dev/null); then
    echo "check-release-version: cannot read $1 at $rev" >&2
    exit 2
  fi
  found=$(printf '%s\n' "$text" | sed -n '/<key>CFBundleShortVersionString<\/key>/{n;s/^[[:space:]]*<string>\(.*\)<\/string>[[:space:]]*$/\1/p;}' | head -n 1)
  if [ -z "$found" ]; then
    echo "check-release-version: no CFBundleShortVersionString in $1 at $rev" >&2
    exit 2
  fi
  printf '%s\n' "$found"
}

if ! source=$(git -C "$repo" show "$rev:Sources/NotchedCore/Notched.swift" 2>/dev/null); then
  echo "check-release-version: cannot read Sources/NotchedCore/Notched.swift at $rev" >&2
  exit 2
fi

version=$(printf '%s\n' "$source" | sed -n 's/^[[:space:]]*public static let version = "\(.*\)"[[:space:]]*$/\1/p' | head -n 1)
if [ -z "$version" ]; then
  echo "check-release-version: no version line in Sources/NotchedCore/Notched.swift at $rev" >&2
  exit 2
fi

measure=$(plist_version apps/Measure/Resources/Info.plist) || exit 2
notchfit=$(plist_version apps/NotchFit/Resources/Info.plist) || exit 2

status=0
if [ "$tag" != "$version" ]; then
  echo "tag $tag but Notched.version is $version at $rev" >&2
  status=1
fi
if [ "$tag" != "$measure" ]; then
  echo "tag $tag but apps/Measure/Resources/Info.plist CFBundleShortVersionString is $measure at $rev" >&2
  status=1
fi
if [ "$tag" != "$notchfit" ]; then
  echo "tag $tag but apps/NotchFit/Resources/Info.plist CFBundleShortVersionString is $notchfit at $rev" >&2
  status=1
fi
exit $status
