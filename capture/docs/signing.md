# Signing Mimeo

`apps/Mimeo/scripts/build-app.sh` signs the app with a stable identity and the Hardened Runtime; the App Sandbox is off. It never signs ad hoc. macOS keys the Screen Recording grant to the app's signature, and an ad-hoc signature changes with every build, so each rebuild would lose the grant.

## Create an identity

Use an Apple Development certificate if there is one. Otherwise create a self-signed one:

1. Open Keychain Access, then Keychain Access > Certificate Assistant > Create a Certificate.
2. Name it (for example `Mimeo Development`), choose Identity Type "Self-Signed Root" and Certificate Type "Code Signing", and create it.
3. Check that it is listed:

   ```sh
   security find-identity -v -p codesigning
   ```

The same identity can sign NotchAtlas Measure.

## Build

```sh
cd capture/apps/Mimeo
MIMEO_SIGN_IDENTITY="Mimeo Development" sh scripts/build-app.sh
open build/Mimeo.app
```

The script refuses to run without `MIMEO_SIGN_IDENTITY`. The bundle identifier is `com.iamramtin.mimeo`, and the app runs from the menu bar with no Dock icon.

The script also builds the `mimeo` command line and the `mimeo-mcp` server into `Mimeo.app/Contents/Helpers`, signed with the same identity as `com.iamramtin.mimeo.cli` and `com.iamramtin.mimeo.mcp`. The app asks once for each of them, since scripts and agents act through them, and each grant is keyed to the certificate, so it outlasts rebuilds.

## Open at Login

Settings › Open at Login registers the app with `SMAppService`. macOS remembers the app's location, so move it to `/Applications` first; if System Settings › General › Login Items lists it as needing approval, allow it there.
