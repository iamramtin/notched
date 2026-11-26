#!/bin/sh
# Usage: check-release-version.sh <tag> [rev]
# Compares <tag> with Notched.version as committed at <rev> (default HEAD).
# The repository is the current directory's, or NOTCHED_REPO when set, so the script also runs piped to sh.
# Exit 0 when equal, 1 when they differ, 2 on bad usage or an unreadable rev, file, or version line.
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

if ! source=$(git -C "$repo" show "$rev:Sources/NotchedCore/Notched.swift" 2>/dev/null); then
  echo "check-release-version: cannot read Sources/NotchedCore/Notched.swift at $rev" >&2
  exit 2
fi

version=$(printf '%s\n' "$source" | sed -n 's/^[[:space:]]*public static let version = "\(.*\)"[[:space:]]*$/\1/p' | head -n 1)
if [ -z "$version" ]; then
  echo "check-release-version: no version line in Sources/NotchedCore/Notched.swift at $rev" >&2
  exit 2
fi

if [ "$tag" != "$version" ]; then
  echo "tag $tag but Notched.version is $version at $rev" >&2
  exit 1
fi
