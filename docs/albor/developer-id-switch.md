# First Developer ID release

1. On the release Mac install the **Developer ID Application** certificate and its private key in the login Keychain. Keep the old Albor signing identity available for recovery. Confirm the application identity with `security find-identity -v -p codesigning`. Use the 40 uppercase hexadecimal digits and the 10-character Team ID from the same entry.
2. Run `xcrun notarytool store-credentials AlborNotary` interactively. Enter the team, Apple Account and app-specific password when prompted. Keep credentials out of Git and shell history. Configure the signing shell with these three variables, replacing the first two values.

```sh
export ALBOR_DEVELOPER_ID='APPLICATION_CERTIFICATE_SHA1'
export ALBOR_TEAM_ID='TEAM_ID'
export ALBOR_NOTARY_PROFILE='AlborNotary'
ALBOR_SIGNING_MODE=developer-id scripts/albor/notarize --preflight
```

3. Confirm access to the existing Sparkle private key on this Mac. Keep the bundle ID, feed, update key and password item identifiers unchanged. Sparkle permits changing the signing certificate while keeping the update key. See [Sparkle signing](https://sparkle-project.org/documentation/) and [Apple’s notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).
4. With permission to submit to Apple, on the clean reviewed local `albor` branch run `scripts/albor/release --prepare` with no legacy flag. It contacts Apple and builds a candidate without publication. Stop on any failure. Inspect the signed app and mounted copy, both tickets and the DMG assessment. The final DMG bytes must validate against the existing EdDSA public key. If notarization fails, use `xcrun notarytool log SUBMISSION_ID --keychain-profile "$ALBOR_NOTARY_PROFILE"`.
5. Before publishing, use a disposable macOS account or VM. Seed only synthetic Debug logins, preferences, tabs and site keys. Rehearse a staging update from the legacy signer to the new signer with the same test bundle identifier and update key. Confirm the old build accepts the update, restart twice, and test password reads, sync, WebCrypto, downloads, extensions, Dia import, camera, audio, Nook protection refresh and the next update. Also check a clean install from a quarantined download. Hold publication on a failure.
6. Only with separate permission to publish, run `scripts/albor/release` from the same reviewed branch. This rebuilds, notarizes, commits, tags, pushes and publishes. Confirm the public appcast version, URL, length and signature against the published DMG. Check the subsequent update on the staging machine.

## What users can expect

Use the existing updater and keep the same macOS account. Do not remove Albor’s data, delete passwords or reset the Keychain. A different [designated requirement](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/) may trigger new prompts for each protected item. Verify the app’s developer first. A user can allow the read and, if offered, choose Always Allow for that item. Denial can leave the old item inaccessible to the new build. Stop and retain the original data and signing identity if access fails. Never replace an inaccessible secret with a fresh one. The WebCrypto key remains in its existing file during this transition.

The local rehearsal switched a temporary test app from the Albor certificate to ad hoc signing. Its synthetic preferences and file survived. Neither an Apple-signed update nor password authorization has been demonstrated. A prompt-free upgrade cannot be promised.
