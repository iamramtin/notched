# Install

Each method puts `notched` and `notched-mcp` on the `PATH`. Removing either leaves no other trace, because Notched writes no settings.

## From source

```sh
git clone https://github.com/iamramtin/notched && cd notched
swift build -c release
scripts/install.sh            # links both programs into ~/.local/bin, prints each change first
```

`scripts/install.sh --dry-run` shows the changes without making them. `scripts/install.sh status` shows what is installed. `scripts/install.sh remove` removes only what the script added. Requires macOS 13 and Swift 6.0.

## Release archive (Apple silicon)

```sh
shasum -a 256 -c SHA256SUMS
tar xzf notched-0.4.1-macos-arm64.tar.gz
notched-0.4.1/install.sh
```

The archive is not notarised yet. If macOS refuses to open the programs, see [Details](#details).

## Homebrew (planned)

```sh
brew install iamramtin/tap/notched
```

## Details

<details><summary>Quarantine on an unnotarised archive</summary>

`xattr -dr com.apple.quarantine notched-0.4.1` removes the download mark. Whether to run it is the user's decision.
</details>

<details><summary>Profiles bundle</summary>

The programs read published profiles from `Notched_NotchedProfiles.bundle` beside the real file. The install script links the programs and does not copy them, so the bundle is always found. A copied binary without the bundle finds no profile.
</details>
