# Albor release signing

The normal release command now requires a Developer ID Application certificate. The existing Albor certificate remains available through an explicit legacy mode while the migration is pending. Neither mode changes the Nook import schedule, blocker sources, Sparkle feed URL or Sparkle public key. Debug can still use the local identity or ad hoc signing.

## Before the first Apple-signed release

Set the following environment variables for the signing Mac only. Keep the certificate's private key and notary credentials in the Keychain.

| Variable | Value |
| --- | --- |
| ALBOR_DEVELOPER_ID | Uppercase, 40-character SHA-1 fingerprint of the Developer ID Application signing identity |
| ALBOR_TEAM_ID | 10-character Apple team identifier for that certificate |
| ALBOR_NOTARY_PROFILE | Name of a tested notarytool Keychain profile for that team |

From a clean checkout on the albor branch, run `scripts/albor/release --prepare` to build a candidate. **This sends the app and DMG to Apple for notarization** and uses the existing Sparkle signing key. It stops before editing the project version, committing, tagging, pushing or changing the appcast. Each run uses a separate directory under `build/release/`. A normal release builds and checks a fresh candidate. It does not publish an older prepared file.

The signing policy checks the leaf certificate fingerprint, Apple certificate chain, team, timestamp, Hardened Runtime and sealed entitlements. Only camera, microphone and Apple Events are requested for the main app. The release rejects debugging and runtime exceptions. It verifies Sparkle's helpers and framework individually. After Apple accepts each submission the release staples and checks the ticket, checks distribution policy, verifies the mounted app and compares its contents with the signed build. Sparkle signs the final DMG bytes.

If a submission fails, inspect the submission ID with `xcrun notarytool log` using the same profile. Resolve the cause and prepare again. A timeout does not guarantee that Apple stopped processing the submission.

Before publishing, rehearse a real upgrade from the latest public build on a disposable Mac or VM using a staging feed. Verify new and upgraded installs on supported macOS versions. Check cold launch, logins, stored WebCrypto data, Keychain access, camera, microphone, browser imports, extensions, downloads, Nook protection refresh and subsequent update discovery. Do not rotate the Sparkle key or change the bundle ID during the signer migration. A changed signing identity may cause permission prompts.

## Existing certificate during the transition

`scripts/albor/release --prepare --legacy` builds and verifies a local-certificate candidate without contacting Apple's notary service or publishing to GitHub. It still needs the pinned Albor identity and Sparkle signing key. The Sparkle helpers use Hardened Runtime. The main executable cannot use full library validation with this identity because the local certificate lacks an Apple Team ID. No library validation exception is added.

When intentionally publishing an existing-channel maintenance update before migration, the usual release command needs the explicit `--legacy` flag. Keep the version and optional notes file after the flags. Retire this mode once the first Developer ID update has shipped. A missing Apple credential never switches a normal release into legacy mode.

## Local checks

Run `scripts/run-checks.sh check-albor-release.py` for offline regression tests. The checks simulate the Apple services and do not certify a real submission. The actual release requires Apple's acceptance and successful verification on macOS.

See [Apple's notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and [Sparkle's signing guidance](https://sparkle-project.org/documentation/sandboxing/).

## Security checks and incident recovery

Run `scripts/albor/release --security-checks` on macOS with an interactive login session. This uses the resolved dependencies, offline signing and Nook merge rehearsals, an unsigned Debug build, and disposable app identities for the browser checks. Both release modes run it before the distribution build. A green local run does not establish that GitHub ran the job or that an update installed.

The release script verifies the proposed feed before pushing it. After publication, obtain the public feed and versioned DMG independently. From the trusted checkout, verify those files against a known good installation and the **expected** version and build from the approved release record. Never derive the expected version from the downloaded feed.

```sh
python3 -I scripts/albor/verify-feed.py /Applications/Albor.app appcast.xml Albor-0.4.17.dmg 0.4.17 23
```

The example uses a historical version. Record the approved commit, build, image SHA-256, signing identity, verification output and a clean upgrade result in the private release record. The signature covers the DMG. Checking XML fields is an additional consistency check and does not authenticate the entire feed.

| Event | Release owner action | Evidence before resuming |
| --- | --- | --- |
| Nook publishes an urgent fix | Dispatch the existing Albor Nook merge workflow. Verify the upstream commit, review the PR or conflict issue and run the checks. | Reviewed merge, successful Debug checks and a tested candidate |
| GitHub release exists but Pages failed | Pause publication. Compare the tag and both assets to the signed candidate. Recover the feed from the last trusted Pages revision and the verified candidate. Never reuse a build number for different bytes. | Offline verification of the recovered entry and independent verification of the served files |
| A published update fails to start | Stop advertising that entry. Preserve the signed files and logs, reproduce on a disposable install, then issue a corrected build with a higher build number. | Fresh install and in-place upgrade from affected and previous versions |
| Suspected signing key or repository compromise | Freeze releases, restrict affected credentials, preserve audit logs and use an independent channel to notify users. Involve Apple for a compromised Developer ID. Plan recovery from a known good install with an independent trust path. | Reviewed credential replacement and successful migration rehearsal. Never assume a compromised key alone can establish its replacement. |
| A WebCrypto key cannot be read | Preserve the key and website data together. Inspect owner and permissions without printing key bytes. Never delete or regenerate a damaged key as an automatic repair. | A known good backup restores the original key and opens a synthetic stored record |

The maintainer receiving a report owns triage until assigning it explicitly. Use a private reporting channel. Record affected versions, impact, dates and a minimal reproduction with synthetic data. Keep passwords, cookies, browsing history and private key material out of issue reports. After remediation, publish affected and fixed versions, user actions, and the date of the next update.

## App Sandbox trial

Run `python3 -I scripts/tests/check-browser-windows.py build/security-dd --sandbox` after the checks-only build. The disposable app links the real Albor Debug library and loads a local document through WebKit. It must read its own file and be denied access to the external test file. macOS manages a disposable sandbox container. The trial does not change the main app's entitlements.

Before adopting the entitlement in production, rehearse profile migration, folder bookmarks across restarts, user-chosen downloads, imports, Keychain access, extension hosts and the installer and downloader services in [Sparkle’s sandbox guide](https://sparkle-project.org/documentation/sandboxing/). Run a signed upgrade and the next update check on supported macOS versions. Release remains unsandboxed pending that work.

## Runtime policy and verification

- The app needs com.apple.security.device.audio-input and com.apple.security.device.camera for sites that the user allows to use the microphone or camera.
- com.apple.security.automation.apple-events lets the Dia importer request permission to read tabs from Dia. macOS still asks for consent.
- WebKit runs JavaScript in separate processes. The app gets no JIT, unsigned executable memory, library validation or DYLD environment exception. No helper inherits the browser’s permissions. The downloader alone can retain Sparkle’s sandbox and outbound network entitlements.
- The release checks the Mach-O inventory against the inside-out signing order before signing and again during verification. A Sparkle layout change requires an explicit review. Deep verification never signs code.
- Ticket validation runs on the app, the disk image and the mounted app. The app must pass both distribution and execution checks. The disk image must pass an open assessment of its primary signature. An install assessment is for an installer package.
- A separate Debug build without the Debug dylib was signed with Albor Release Signing, runtime enabled and Release.entitlements. Static verification passed. It had no Team ID. The loader aborted before launch while mapping Sparkle because the Team IDs differed. Extensions, updates and Dia import were unreachable. Leave legacy signing unchanged.

See [the switch checklist](developer-id-switch.md).
