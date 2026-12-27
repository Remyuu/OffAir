# Publishing an OffAir update

The standard Apple silicon app reads [appcast.xml](https://github.com/Remyuu/OffAir/releases/latest/download/appcast.xml) from the latest stable GitHub release. Each feed points to an immutable, version-specific ZIP. Keep the feed on **every** new stable release. A draft or prerelease does not advance this URL.

1. On an Apple silicon Mac, increase `offairVersion` in `Sources/OffAirApp/CommandLine.swift`. Use three numeric components. Run `scripts/test.sh --no-parallel` and check the release notes. Commit the changes.
2. Set `OFFAIR_SIGNING_KEY_FILE` to the path of the existing Sparkle EdDSA key file if it is outside the local Git metadata. Keep an encrypted backup separate from the checkout. Never commit the file, put its contents on a command line or upload it. The matching public key in `Resources/UpdateKey.pub` is embedded in the app. Replacing it without a migration will strand installed copies.
3. Run `scripts/package-release.sh`. It stages a separate bundle under `build/release/`, uses the pinned Sparkle tools, generates a signed appcast, and checks both signatures, version, URL and length. Use only the new assets directory printed on success. Do not edit the signed XML or re-compress the ZIP.
4. Push the tested commit and a matching numeric Git tag, for example `0.8.0`. Create a draft release for that tag with all three assets from the directory. Check the draft, then publish it as the latest stable release.
5. Fetch the latest feed and the ZIP linked from its enclosure without signing in. Compare both against the local SHA256SUMS and confirm the extracted app passes `codesign --verify --deep --strict OffAir.app` and reports the expected version with `OffAir.app/Contents/MacOS/OffAir --version`.

The app signature is ad hoc. Sparkle signatures authenticate updates to an installed copy. Initial downloads do not carry a Developer ID signature or Apple notarization.
