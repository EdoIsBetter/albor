# Albor's security work

What Albor has added, and how the work is done. To report a problem, see [SECURITY.md](../../SECURITY.md).

## How we work

- **Open source first.** We use well-known, maintained projects before writing our own, and credit them in the file and in [THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md).
- **Tests never touch your browser.** They run in a separate Debug app with its own temporary data.
- **Every release is checked first.** The security and launch tests must pass before a release is built.
- **Details stay private until fixed.** Open issues are handled through private reports, not in this file.

## Added in 0.4.20

**Browsing**
- HTTPS-only browsing, with a clear warning before an unencrypted page opens.
- Strict protection for each space, using WebKit's own Lockdown Mode settings for pages. It also applies to pages that are already open, without losing what you typed.
- Full screen uses WebKit's own, with a short "Press esc" notice.

**Your data**
- Folder sync is encrypted, and Macs are paired with a code.
- Only reviewed settings can travel between Macs.

**Control by other apps**
- Browser control is off by default, limited to this Mac, and shows an indicator while it runs.

**Releases**
- Ad and tracker lists must be recent, with their sources and hashes recorded.
- Signatures are verified before anything is published.
- GitHub scans the code, its workflows and its dependencies.
- Updates from Nook go through a review before they're merged.

## Planned

- More review of the features that connect websites, extensions and the assistant to the browser.
- Signed build records.
- Apple Developer ID signing and notarization.
- The macOS App Sandbox. See [the plan](sandbox-plan.md).
