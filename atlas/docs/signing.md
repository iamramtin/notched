# Signing the Measure app

`apps/Measure/scripts/build-app.sh` signs the app with a stable identity and the Hardened Runtime. It never signs ad hoc: an ad-hoc signature changes with every build, and macOS keys its per-app settings to the signature.

## Create an identity

Use an Apple Development certificate if there is one. Otherwise create a self-signed one:

1. Open Keychain Access, then Keychain Access > Certificate Assistant > Create a Certificate.
2. Name it (for example `NotchAtlas Development`), choose Identity Type "Self-Signed Root" and Certificate Type "Code Signing", and create it.
3. Check that it is listed:

   ```sh
   security find-identity -v -p codesigning
   ```

## Build

```sh
cd atlas/apps/Measure
NOTCHATLAS_SIGN_IDENTITY="NotchAtlas Development" sh scripts/build-app.sh
open "build/NotchAtlas Measure.app"
```

The script refuses to run without `NOTCHATLAS_SIGN_IDENTITY`. The app needs no permissions: it draws on the screen and reads display facts, and never captures the screen.
