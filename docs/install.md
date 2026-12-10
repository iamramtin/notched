# Install

For anyone who wants `notched` and `notched-mcp` on the `PATH`. Requires macOS 13 and Swift 6.0 or later (Xcode 16 or its Command Line Tools). The portable parts also build on Linux. Notched writes no settings, so removing the programs leaves nothing behind.

## From source

```sh
git clone https://github.com/iamramtin/notched && cd notched
swift build -c release
swift run -c release notched --version
```

```
0.4.0
```

The package has two programs, so a plain `swift run` stops with `multiple executable products available`. Name the product, as above, or run `.build/release/notched`.

## Put it on the PATH

`scripts/install.sh` links both programs into `~/.local/bin` and adds that folder to the `PATH` in the shell's rc file. It prints each change before making it and changes nothing on a repeat run.

```sh
sh scripts/install.sh --dry-run   # print the changes only
sh scripts/install.sh             # link notched and notched-mcp, add the PATH line if needed
sh scripts/install.sh status      # what is linked, and whether the folder is on the PATH
```

After an install, before a new terminal has read the rc file, `status` prints, with the home folder shown as `/Users/someone`:

```
programs: /Users/someone/notched/.build/release
notched: linked in /Users/someone/.local/bin
notched-mcp: linked in /Users/someone/.local/bin
PATH: /Users/someone/.local/bin is not on the PATH
rc: /Users/someone/.zshrc has the marked line
version: 0.4.0
```

| Behaviour | Detail |
|---|---|
| Names already taken | Reported and skipped: a file or link that is not the script's own is never replaced |
| rc file | `~/.zshrc`, or `~/.bash_profile` when `SHELL` is bash; one line marked `# added for notched`, after a backup to `FILE.notched-backup` |
| Overrides | `--bin DIR` and `--rc FILE` |
| Profiles | Compiled into the programs, so a copied `notched` still finds them |
| Links | Break when the clone moves or `.build` is removed |

Open a new terminal, then run `notched --version`.

The last step is the edge check. `notched check` opens NotchFit in check mode and draws the profile's outline over the whole built-in display as a one-pixel line. It looks for `NotchFit.app` beside the program, in `/Applications`, in `~/Applications`, and in `apps/NotchFit/build` of the clone, and exits 1 with the build command when none is there. NotchFit is built and signed on its own ([Build NotchFit](checking.md#build-notchfit)); [Check a profile](check-a-profile.md) describes the screen.

```sh
notched check
```

## Remove

```sh
sh scripts/install.sh remove
```

It deletes a link only when it points into this install, deletes only the marked rc line (after a backup), and keeps `~/.local/bin`; `rmdir ~/.local/bin` removes it when empty.

## Release archive

Each release has `notched-VERSION-macos-arm64.tar.gz` for Apple silicon and a `SHA256SUMS` file. The programs are not notarised, so macOS can refuse to open them after a download.

```sh
shasum -a 256 -c SHA256SUMS
tar xzf notched-0.4.0-macos-arm64.tar.gz
xattr -dr com.apple.quarantine notched-0.4.0
```

`shasum` prints `notched-0.4.0-macos-arm64.tar.gz: OK`. Removing the quarantine mark is the user's own decision. To link the programs, copy `scripts/install.sh` from a clone into `notched-0.4.0/` and run `sh notched-0.4.0/install.sh`; keep the folder where it is.
