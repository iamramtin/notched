# Security policy

For anyone who has found a vulnerability in Notched, and anyone judging which inputs it treats as hostile. It says how to report one privately and what the scope is.

## Reporting a vulnerability

Report privately through GitHub's private vulnerability reporting on this repository: open the **Security** tab and choose **Report a vulnerability**. Don't open a public issue for a suspected vulnerability. Notched is a single-maintainer project, so acknowledgement and fixes are best effort.

## Scope

Notched runs locally, makes no network requests, and needs no permissions: it reads display facts and never captures the screen. The inputs to treat as hostile are the files and arguments it is given:

- **Profile files.** A profile is checked against the schema and its semantic rules before any geometry runs. A contour with a vertex outside the panel, a gap over 0.25 px, the wrong winding, or a self-crossing edge is refused, and the digest must match the canonical form.
- **Evidence and logs.** `notched reduce` reads observer trial logs, session files, and 16-bit TIFF, PNG, or PFM images. JPEG and HEIC are refused.
- **MCP tool arguments.** `notched-mcp` takes the same arguments as the command line, over standard input and output.

Notched Measure and NotchFit write files only under `~/Library/Application Support/Notched Measure` and `~/Library/Application Support/Notched`, or under the folder `--seeds DIR` names for NotchFit. Both keep the contributor's handle in the app's own preferences. Each asks for a handle, not a real name, but cannot enforce that, so a contributor chooses one that is not a real name.

## Supported versions

Only the latest release receives fixes.
