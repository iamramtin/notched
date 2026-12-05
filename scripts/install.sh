#!/bin/sh
# Installs, checks, and removes the links that put `notched` and `notched-mcp` on the PATH.
#
#   sh scripts/install.sh [--dry-run] [--bin DIR] [--rc FILE] [install|status|remove]
#
# Run from a clone (programs in .build/release) or from an unpacked release archive (programs beside this script).
# Each change is printed before it is made, and a repeat run changes nothing. The only file edited besides the links
# is the shell rc file, and only one marked line in it; a backup, FILE.notched-backup, is written before the first edit.
set -eu

marker='# added for notched'
names='notched notched-mcp'
dry=0
bin="$HOME/.local/bin"
rc=
action=install

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1 ;;
    --bin) shift; [ $# -gt 0 ] || { echo "install: --bin needs a folder" >&2; exit 2; }; bin=$1 ;;
    --rc) shift; [ $# -gt 0 ] || { echo "install: --rc needs a file" >&2; exit 2; }; rc=$1 ;;
    install | status | remove) action=$1 ;;
    -h | --help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "install: unknown argument $1 (try --help)" >&2; exit 2 ;;
  esac
  shift
done

here=$(cd "$(dirname "$0")" && pwd)
if [ -x "$here/notched" ]; then
  src=$here
elif [ -x "$here/../.build/release/notched" ]; then
  src=$(cd "$here/../.build/release" && pwd)
else
  echo "install: no built programs found; run 'swift build -c release' in the clone first" >&2
  exit 1
fi

if [ -z "$rc" ]; then
  case "${SHELL:-}" in
    */bash) rc="$HOME/.bash_profile" ;;
    *) rc="$HOME/.zshrc" ;;
  esac
fi

say() { printf '%s\n' "$*"; }
# runs a change unless this is a dry run; the description is printed either way
act() {
  desc=$1; shift
  if [ "$dry" -eq 1 ]; then say "would: $desc"; else say "$desc"; "$@"; fi
}

on_path() { printf '%s\n' "$PATH" | tr ':' '\n' | grep -Fx "$bin" >/dev/null 2>&1; }
rc_has_line() { [ -f "$rc" ] && grep -F "$marker" "$rc" >/dev/null 2>&1; }
link_target() { readlink "$bin/$1" 2>/dev/null || true; }
backup_rc() {
  if [ -f "$rc" ] && [ ! -e "$rc.notched-backup" ]; then
    act "back up $rc to $rc.notched-backup" cp "$rc" "$rc.notched-backup"
  fi
}

do_install() {
  status=0
  [ -d "$bin" ] || act "create $bin" mkdir -p "$bin"
  for n in $names; do
    t=$(link_target "$n")
    if [ "$t" = "$src/$n" ]; then
      say "ok: $bin/$n already links to $src/$n"
    elif [ -e "$bin/$n" ] || [ -L "$bin/$n" ]; then
      say "skip: $bin/$n exists and is not this install's link${t:+ (points to $t)}; remove it first to link $n" >&2
      status=1
    else
      act "link $bin/$n -> $src/$n" ln -s "$src/$n" "$bin/$n"
    fi
  done
  if on_path; then
    say "ok: $bin is already on the PATH"
  elif rc_has_line; then
    say "ok: $rc already has the PATH line; open a new terminal to read it"
  else
    backup_rc
    act "append the PATH line to $rc" append_line
    say "open a new terminal, then run: notched --version"
  fi
  return $status
}

append_line() {
  # the leading newline keeps the line apart from a last line that has no newline; `>>` keeps a symlinked rc a symlink
  printf '\n%s\n' "export PATH=\"$bin:\$PATH\" $marker" >> "$rc"
}

remove_line() {
  tmp=$(mktemp)
  sed "\\|$marker\$|d" "$rc" > "$tmp"
  # cat rather than mv: the rc file stays the same file, or the same link
  cat "$tmp" > "$rc"
  rm -f "$tmp"
}

do_remove() {
  for n in $names; do
    t=$(link_target "$n")
    if [ "$t" = "$src/$n" ]; then
      act "remove $bin/$n" rm "$bin/$n"
    elif [ -e "$bin/$n" ] || [ -L "$bin/$n" ]; then
      say "keep: $bin/$n is not this install's link${t:+ (points to $t)}"
    else
      say "ok: $bin/$n is not there"
    fi
  done
  if rc_has_line; then
    backup_rc
    act "delete the marked line from $rc" remove_line
  else
    say "ok: $rc has no line marked '$marker'"
  fi
  say "kept: $bin itself; 'rmdir $bin' removes it when empty"
}

do_status() {
  say "programs: $src"
  for n in $names; do
    t=$(link_target "$n")
    if [ "$t" = "$src/$n" ]; then say "$n: linked in $bin"
    elif [ -n "$t" ]; then say "$n: $bin/$n points elsewhere ($t)"
    elif [ -e "$bin/$n" ]; then say "$n: $bin/$n is a file, not a link"
    else say "$n: not linked"; fi
  done
  if on_path; then say "PATH: $bin is on the PATH"; else say "PATH: $bin is not on the PATH"; fi
  if rc_has_line; then say "rc: $rc has the marked line"; else say "rc: $rc has no marked line"; fi
  if [ "$(link_target notched)" = "$src/notched" ]; then
    say "version: $("$bin/notched" --version 2>&1 || true)"
  fi
}

case "$action" in
  install) do_install ;;
  remove) do_remove ;;
  status) do_status ;;
esac
