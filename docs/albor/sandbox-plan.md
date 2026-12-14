# Planning the macOS App Sandbox

This is a plan for a separate, opt-in Debug configuration first. No shipping capability, entitlement, data path, signing identity or update feed changes in this task. Keep the existing download build available until upgrades and imports pass on disposable Macs. Treat sandboxing, Developer ID signing and the WebCrypto migration as separate transitions so each can be rolled back.

## What users might lose

Chrome and Safari profile discovery and direct database import may stop working even with Full Disk Access. Consent for a file does not grant access to sibling files, keychains, Apple Events or another app’s container. Dia live tab import depends on the target app, automation consent and a sandbox permission. Exported bookmarks or manually selected data may be the only portable fallback. Local HTML with sibling files may need a second folder selection. Desktop extension integrations, terminal-launched tools, moving the browser into Applications and reconnecting a companion to the local control server also need new flows or may be unavailable.

[DuckDuckGo’s Mac guidance](https://duckduckgo.com/duckduckgo-help-pages/get-duckduckgo/get-duckduckgo-browser-on-mac/) describes loss of local file access and connections to other apps in its store build. Those are product limitations to test for Albor. Apple provides user-selected file access. Do not promise parity before testing.

## Reference implementation

DuckDuckGo’s [Apple repository](https://github.com/duckduckgo/apple-browsers/tree/2e0c5172df01f2c3e670338d9edb91acceec9acf/macOS) maintains target-specific policies in one source tree. Compare [DuckDuckGoAppStore.entitlements](https://github.com/duckduckgo/apple-browsers/blob/2e0c5172df01f2c3e670338d9edb91acceec9acf/macOS/DuckDuckGo/DuckDuckGoAppStore.entitlements) with [DuckDuckGo.entitlements](https://github.com/duckduckgo/apple-browsers/blob/2e0c5172df01f2c3e670338d9edb91acceec9acf/macOS/DuckDuckGo/DuckDuckGo.entitlements). The store target requests sandbox, outgoing network, user-selected and Downloads access, with separate capabilities for devices, files and services. Its groups and temporary exceptions are specific to DuckDuckGo. Keep separate entitlement checks per Albor build. The direct workflow in [macos_build_notarized.yml](https://github.com/duckduckgo/apple-browsers/blob/2e0c5172df01f2c3e670338d9edb91acceec9acf/.github/workflows/macos_build_notarized.yml) validates artifacts with [validate_release_artifact.sh](https://github.com/duckduckgo/apple-browsers/blob/2e0c5172df01f2c3e670338d9edb91acceec9acf/macOS/scripts/validate_release_artifact.sh). Use this separation for distribution tests.

The [repository licence](https://github.com/duckduckgo/apple-browsers/blob/2e0c5172df01f2c3e670338d9edb91acceec9acf/LICENSE.md) was checked at this revision. It uses Apache 2.0 with restrictions on separate assets. No code, fonts, icons or branding were copied. A future port needs the file copyright under the Albor GPL header, modification notes, an entry in THIRD_PARTY_NOTICES.md with URL, revision, full licence and applicable NOTICE, and a check for per-file terms.

## Access decisions

Use [Apple’s file access guide](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox). For persistent folder access, obtain explicit consent with NSOpenPanel, request only the required scope, store an app-scoped security-scoped bookmark in the container and resolve it with security scope. Refresh stale bookmarks, balance successful startAccessingSecurityScopedResource calls with stopAccessingSecurityScopedResource, and hold the grant through asynchronous completion. A failed or revoked grant stops the operation and requests a fresh selection. Never silently substitute the user’s home folder. Keep grants and paths out of sync.

| Area and examples | Proposed behavior and acceptance check |
| --- | --- |
| App startup, defaults, legacy migration, profile stores, tabs, histories and indexes | Resolve Library, caches and temporary locations through the container. A separate migration assistant should request the old data folder or an explicit export. Snapshot related database files consistently, stage copies, validate counts and roll back on failure. Never open the same mutable store from two builds. Test empty, existing, locked and partial profiles. |
| Notes, bookmarks, focus state, custom imagery, boosts, spaces, search memory and lookup | Keep state and archives in the container. Use a user-confirmed import, NSSavePanel for exports and scoped access to retained external images. Verify a fresh launch with the original drive removed. Bundle resources stay read only. |
| Downloads, PDF, preview, export, drag and drop, pasteboard, upload and local navigation | Use user-selected read/write privileges and save panels, Downloads read/write only for automatic saves there. Bookmark custom destinations. Copy provider URLs during the grant, ask separately before reading HTML siblings and reauthorize on reopen, reveal or recycle. Keep quarantine on final regular files and verify descriptor-based extended attributes, including after moves. Fail closed on links, attribute failure and provider replacement. |
| Chrome and Arc | AlborChromeImport.swift, ImportManager and onboarding must stop walking other profiles without a grant. Ask for the selected export or profile with NSOpenPanel. Prefer exported bookmarks and user-selected CSV, protect temporary copies and never log rows. A denied History or Local State read should offer partial import. Treat live Chrome tabs as separate automation consent. |
| Safari | AlborSafariImport.swift reads SafariTabs.db, per-profile History.db and Bookmarks.plist and can ask Safari for tabs. Prefer an export or a confirmed panel for accessible copies. Protected container access may still fail. Present supported subsets explicitly. |
| Dia | Keep the CSV or file route independent of live import. Verify the installed target identifier against the onboarding value `company.thebrowser.dia`. Prefer scripting targets where supported. Otherwise evaluate `com.apple.security.temporary-exception.apple-events` scoped only to that identifier plus automation entitlement, usage description and user consent. Test denial and absence. Never grant a wildcard. Chrome and Safari automation need their own reviews. See [Apple’s exception guidance](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html). |
| Login passwords, AI keys, biometric integrations, sync secret and WebCryptoMasterKey | Preserve designated requirements and Keychain services. Check AlborKeychainGate before access. Verify reads against synthetic data before migration and stop on denial. Preserve the existing 0600 WebCrypto file through an explicit data migration, verify site decryption, retain rollback data. Defer the separately approved Keychain move until Developer ID is live. |
| Folder sync, external providers and iCloud Drive | Bookmark the selected directory on each Mac. Coordinate reads, replacement and deletion with the file provider, handle unmaterialized files and offline conflicts, and keep authentication, counters and migration checks. Never generate a replacement key because a grant or provider is unavailable. Test revoked access and simultaneous writers. |
| WebKit stores, cookies, service workers, restored tabs, scriptlets and blockers | Let WebKit manage its data stores. Rebuild derived caches and rule lists in the container. Verify persistent profiles and ephemeral windows stay separate. Allow outbound HTTPS for browsing, Nook feeds and existing list updates. Preserve manual bundle refresh checks. Test after moving the container and while offline. |
| Extensions and native messaging | Import packages through confirmed files, extract into container staging with an in-process library or signed sandbox-compatible helper, validate before activation. Do not assume /usr/bin/unzip, external host manifests or host executables work. Prefer reviewed in-process adapters or signed, scoped XPC services. Test Bitwarden integration and fail with a visible unsupported result if external hosts are unavailable. |
| AI, MCP, local control and automation | Network clients need outbound access. Isolate arbitrary stdio Process launch from the sandboxed edition. Evaluate incoming network entitlement only if retaining the opt-in loopback server. Keep token rotation, restricted headers and throttling. Its 0600 token moves inside the container, so test companion discovery without broad grants. Bookmark the Downloads/Nook MCP folder when required. Recheck symlink confinement. |
| External schemes, opening and locating apps, Finder, sharing and printing | Use NSWorkspace and system pickers with scoped URLs, retain existing scheme confirmations, handle missing handlers and denied access. Prefer NSSharingService and print panels with reviewed printing privileges. Keep file access alive while handing off to another app. Test user cancellation, external URLs and default-browser registration. |
| Camera, microphone, location, notifications, screen capture, shortcuts and picture-in-picture | Keep site consent separate from OS authorization. Test each feature with its own minimal capability and denied consent. Review global event monitoring and accessibility requirements on a clean account. Justify or remove the existing Debug PIPAgent lookup instead of inheriting it in Release. Test performance tools without access to other processes. |
| Self-installation, Sparkle, signature and quarantine | Remove self-moving, shell relaunch, eject and quarantine stripping from the sandboxed route. Use an ordinary user install. For direct distribution follow [Sparkle sandboxing](https://sparkle-project.org/documentation/sandboxing/). Enable SUEnableInstallerLauncherService and scope the Mach lookups to the product ID with -spks and -spki suffixes. A browser already has network access, so enable the optional downloader service only if required. Sign nested services inside out. Verify the old signed app accepts the resulting DMG and updates twice. A future store edition must use its store updater instead. |
| Debug snapshots, developer exports and diagnostics | Keep commands and output inside a test container or an explicitly picked folder. Replace fixed home-directory fixtures. Never make production data accessible for tests. Keep logs free of credentials, URLs and profile contents. |

## Staging and rough effort

Sizes are engineering estimates for one developer, excluding review queues and Apple enrollment.

1. **2–4 days.** Add a separate Debug target policy, isolated identity and signed capability inventory. Start from the existing SandboxCheck fixture. Verify confinement and outbound browsing.
2. **5–8 days.** Prepare container and data migration with rollback, separate profiles, Keychain and site-key continuity. Stop if anything is unreadable.
3. **4–7 days.** Implement scoped selection, Downloads, local content, upload, export, sync and quarantine. Exercise stale grants and disconnected drives.
4. **5–10 days.** Rework browser imports and Apple Events. Record supported subsets per source and validate partial failures.
5. **1–3 weeks.** Review extensions, messaging, AI processes, loopback and companion integrations. Decide what can ship in each target before expanding privileges.
6. **4–8 days.** Verify device prompts, sharing and external app interactions. Exercise signed Sparkle updates and rollback on clean and upgraded test Macs. Require owner review of any missing feature before distribution.

## Source inventory

The index below covers first-party macOS application and shared package source at the Task 8 revision. It records source lines for review, including potential and indirect accesses. Some lines only read preferences or bundled resources. Apply all matching policies above. Swift package tests, build products, third-party internals, standalone scripts and the separate iOS application are outside this runtime index. Runtime tracing on a disposable account is still needed for dynamic paths, operating system services and dependency behavior.

Reviewed 1,182 matching lines across 214 files at [f632a2d3](https://github.com/EdoIsBetter/albor/tree/f632a2d3fc4083279c29c283e148632f7d5d64d3) locally. Use the local Git history until this revision is published. The search covered `FileManager`, `NSOpenPanel`, `Process`, `NSAppleScript`, `NSWorkspace`, `URL(fileURLWithPath:`, `homeDirectory` and related APIs for system services, storage, notifications, Keychain, WebKit, POSIX file handles and quarantine.

| Source relative to repository root | Calls and references | Lines |
| --- | --- | --- |
| `App/Albor/AlborAppMover.swift` | `Bundle.main`, `FileManager`, `Process`, `URL(fileURLWithPath`, `homeDirectoryForCurrentUser` | 17, 26, 28, 29, 67, 91, 92, 100, 104, 105 |
| `App/Albor/AlborBookmarkCard.swift` | `AppStorage`, `NSPasteboard`, `UserDefaults`, `rename` | 211, 368, 369, 382, 471, 472, 478 |
| `App/Albor/AlborBrandViews.swift` | `Bundle.main` | 123 |
| `App/Albor/AlborBrowserControl.swift` | `Darwin.write`, `FileManager`, `rename`, `unlink` | 32, 38, 39, 40, 46 |
| `App/Albor/AlborDebugSnapshot.swift` | `.write(to`, `FileManager`, `Process`, `URL(fileURLWithPath`, `contentsOf:` | 28, 30, 31, 39, 40, 45, 46, 47, 55, 64, 86, 88 |
| `App/Albor/AlborExportSpaces.swift` | `.write(to`, `NSSavePanel`, `NSSound`, `NSWorkspace` | 19, 25, 26, 28 |
| `App/Albor/AlborFocus.swift` | `NSSound`, `UNNotificationRequest`, `UNUserNotificationCenter`, `UserDefaults` | 34, 214, 252, 257, 266, 270, 271, 277, 296 |
| `App/Albor/AlborFocusPanels.swift` | `NSScreen`, `UserDefaults` | 49, 55, 56, 72, 75, 169 |
| `App/Albor/AlborFocusViews.swift` | `AppStorage` | 72, 147, 148, 149, 150, 250 |
| `App/Albor/AlborGlanceChip.swift` | `AppStorage`, `NSWorkspace` | 23, 24, 25, 26, 27, 47 |
| `App/Albor/AlborGlobalShortcut.swift` | `.write(to`, `Process`, `UserDefaults` | 58, 84, 85 |
| `App/Albor/AlborHelp.swift` | `NSScreen` | 132 |
| `App/Albor/AlborIntro.swift` | `.write(to`, `Bundle.main`, `NSScreen`, `NSTemporaryDirectory`, `NSWorkspace`, `URL(fileURLWithPath`, `UserDefaults`, `contentsOf:` | 30, 31, 35, 54, 61, 98, 99, 153, 160, 451, 452 |
| `App/Albor/AlborIntroHandoff.swift` | `Bundle.main`, `NSScreen`, `Process`, `contentsOf:` | 41, 42, 45, 81, 82, 142, 155, 159 |
| `App/Albor/AlborNewTabCustomize.swift` | `.write(to`, `AppStorage`, `FileManager`, `NSOpenPanel`, `NSSound`, `NSTemporaryDirectory`, `URL(fileURLWithPath`, `UserDefaults`, `contentsOf:` | 23, 162, 163, 164, 165, 166, 167, 210, 225, 227, 233, 238, 240, 244, 271, 273, 274, 275, 276, 277, 353, 402, 403, 404, 405, 443, 466, 467, 490, 530, 533 |
| `App/Albor/AlborNewTabPage.swift` | `AppStorage`, `Bundle.main`, `FileManager`, `applicationSupportDirectory`, `contentsOf:` | 102, 103, 104, 169, 170, 171, 172, 173, 174, 175, 177, 178, 179, 180, 181, 182, 183, 184, 440 |
| `App/Albor/AlborNotes.swift` | `.write(to`, `Bundle.main`, `FileManager`, `applicationSupportDirectory`, `contentsOf:` | 27, 28, 29, 34, 48 |
| `App/Albor/AlborPaperWidgets.swift` | `AppStorage`, `UserDefaults` | 86, 299, 300, 413, 414, 432, 442 |
| `App/Albor/AlborPasswordViews.swift` | `AppStorage`, `NSPasteboard` | 157, 158, 159, 258, 259 |
| `App/Albor/AlborQuickAnswer.swift` | `NSPasteboard` | 270, 271 |
| `App/Albor/AlborSettingsTab.swift` | `rename` | 27 |
| `App/Albor/AlborSpaceMenu.swift` | `rename` | 11, 16 |
| `App/Albor/AlborToasts.swift` | `NSWorkspace` | 224 |
| `App/Albor/AlborTopTabs.swift` | `AppStorage` | 56, 57, 58, 59, 308, 349 |
| `App/Albor/AlborUpdateChip.swift` | `AppStorage` | 34 |
| `App/Albor/AlborUpdatePrompt.swift` | `AppStorage` | 80 |
| `App/Albor/AlborWidgetData.swift` | `UserDefaults` | 48, 136, 361, 364 |
| `App/Albor/AlborWidgets.swift` | `AppStorage`, `NSWorkspace`, `UserDefaults` | 284, 710, 711, 752, 834, 1023 |
| `App/Albor/AlborWindowButtonTray.swift` | `AppStorage` | 76 |
| `App/AppDelegate.swift` | `Bundle.main`, `NSAppleEventDescriptor`, `NSAppleEventManager`, `NSApplicationDelegate`, `NSWorkspace`, `Process`, `SPUStandardUpdaterController`, `SPUUpdater`, `SPUUpdaterDelegate`, `UserDefaults` | 29, 31, 47, 55, 56, 109, 110, 126, 127, 134, 282, 342, 349, 356, 363, 370, 378 |
| `App/LegacyDataMigration.swift` | `Bundle.main`, `FileManager`, `UserDefaults` | 21, 31, 34, 35, 36, 41, 77, 104 |
| `App/NookApp.swift` | `Bundle.main`, `NSApplicationDelegateAdaptor` | 28, 202 |
| `App/NookCommands.swift` | `WKWebsiteDataStore` | 489, 490, 492 |
| `App/Window/WindowFrameInteraction.swift` | `UserDefaults` | 53 |
| `App/Window/WindowView.swift` | `.write(to`, `AppStorage`, `NSHomeDirectory`, `NSTemporaryDirectory`, `Process`, `URL(fileURLWithPath`, `UserDefaults`, `contentsOf:`, `contentsOfFile:` | 34, 35, 41, 42, 43, 44, 161, 166, 167, 186, 192, 193, 197, 202, 203, 213, 215, 219, 232, 243, 248, 256, 268, 275, 289, 297, 309, 310, 322, 324, 339, 344, 367, 383, 406, 409, 429, 430, 433, 435 |
| `Navigation/Sidebar/SidebarBottomBar.swift` | `AppStorage` | 29, 30, 31 |
| `Navigation/Sidebar/SpacesSideBarView.swift` | `AppStorage` | 21, 22, 23, 41 |
| `Nook/Browser/TabsController+macOS.swift` | `NSRunningApplication` | 25 |
| `Nook/Components/Browser/Window/TabCompositorView.swift` | `Bundle.main`, `Process` | 18, 40 |
| `Nook/Components/DevTools/BrowserManager+DevPick.swift` | `.write(to`, `Bundle.main`, `FileManager`, `NSPasteboard`, `cachesDirectory` | 42, 43, 82, 91, 92, 93 |
| `Nook/Components/DevTools/DevBlockerView.swift` | `NSPasteboard` | 127, 128 |
| `Nook/Components/DevTools/DevConsoleView.swift` | `NSPasteboard` | 166, 167 |
| `Nook/Components/DevTools/DevNetworkView.swift` | `NSPasteboard` | 117, 118 |
| `Nook/Components/DevTools/DevPerfView.swift` | `Process` | 19, 37, 43, 61, 96, 99, 106, 128 |
| `Nook/Components/DevTools/DeveloperBar.swift` | `NSPasteboard` | 60, 61, 120, 121 |
| `Nook/Components/DevTools/PortraitCaptureView.swift` | `NSPasteboard`, `NSScreen`, `NSWorkspace`, `contentsOf:` | 191, 193, 194, 221, 222 |
| `Nook/Components/DragDrop/NookDragItem.swift` | `NSPasteboard` | 16, 17, 51, 62 |
| `Nook/Components/DragDrop/NookDragSessionManager.swift` | `NSWorkspace` | 380 |
| `Nook/Components/Extensions/ExtensionActionView.swift` | `contentsOfFile:` | 54 |
| `Nook/Components/Extensions/ExtensionLibraryMoreMenu.swift` | `CLLocationManager`, `NSWorkspace`, `WKWebsiteDataStore` | 149, 158, 188 |
| `Nook/Components/Extensions/ExtensionLibraryView.swift` | `NSPasteboard`, `contentsOfFile:` | 66, 67, 376 |
| `Nook/Components/History/HistoryPageView.swift` | `NSPasteboard` | 315, 316 |
| `Nook/Components/Settings/CacheDetailsView.swift` | `NSPasteboard` | 116, 117, 123, 124 |
| `Nook/Components/Settings/CookieDetailsView.swift` | `NSPasteboard` | 112, 113, 119, 120 |
| `Nook/Components/Settings/PrivacySettingsView.swift` | `AppStorage`, `WKWebsiteDataStore` | 17, 295, 312, 313 |
| `Nook/Components/Settings/SettingsUtils.swift` | `rename` | 89 |
| `Nook/Components/Settings/Tabs/AI.swift` | `AppStorage`, `rename` | 15, 78 |
| `Nook/Components/Settings/Tabs/Extensions.swift` | `NSWorkspace`, `contentsOfFile:` | 82, 273 |
| `Nook/Components/Sidebar/AIChat/SidebarAIChat.swift` | `AppStorage`, `NSPasteboard`, `NSWorkspace` | 384, 638, 639, 879, 880 |
| `Nook/Components/Sidebar/MediaControls/SidebarPiPPanel.swift` | `NSScreen`, `UserDefaults` | 38, 39, 42, 43, 249 |
| `Nook/Components/Sidebar/Menu/DownloadPreviewOverlay.swift` | `FileManager`, `NSPasteboard`, `NSWorkspace`, `QLPreviewView`, `URL(fileURLWithPath` | 98, 102, 103, 140, 150, 151, 157, 159, 190, 191, 196, 202 |
| `Nook/Components/Sidebar/Menu/LibraryOverlay.swift` | `Process` | 312 |
| `Nook/Components/Sidebar/Menu/SidebarMenuBookmarksTab.swift` | `AppStorage`, `NSPasteboard`, `rename` | 22, 228, 229, 240 |
| `Nook/Components/Sidebar/Menu/SidebarMenuDownloadsTab.swift` | `FileManager`, `NSPasteboard`, `NSWorkspace` | 267, 272, 280, 281 |
| `Nook/Components/Sidebar/Menu/SidebarMenuSpacesTab.swift` | `NSItemProvider`, `rename` | 173, 230 |
| `Nook/Components/Sidebar/SidebarResizeView.swift` | `Process` | 49 |
| `Nook/Components/Sidebar/TopBar/TopBarView.swift` | `AppStorage` | 45, 46, 54, 55, 56, 63, 64, 65 |
| `Nook/Components/Sidebar/URLBarView.swift` | `NSPasteboard` | 566, 567 |
| `Nook/Components/TabSwitcher/TabSwitcher.swift` | `Process` | 47, 50 |
| `Nook/Components/WebsiteView/LinkPreviewCard.swift` | `NSPasteboard`, `NSScreen`, `NSSharingService` | 256, 285, 286, 294, 296, 297 |
| `Nook/Components/WebsiteView/WebsiteLoadingIndicator.swift` | `AppStorage` | 28 |
| `Nook/Managers/AIManager/AIConfigService.swift` | `.write(to`, `Bundle.main`, `FileManager`, `UserDefaults`, `applicationSupportDirectory`, `contentsOf:` | 17, 65, 87, 89, 91, 98, 373, 374, 408, 469 |
| `Nook/Managers/AIManager/AIService.swift` | `Bundle.main`, `contentsOf:` | 28, 332 |
| `Nook/Managers/AIManager/MCP/MCPClient.swift` | `Bundle.main` | 14, 98 |
| `Nook/Managers/AIManager/MCP/MCPManager.swift` | `Bundle.main`, `contentsOf:` | 16, 129 |
| `Nook/Managers/AIManager/MCP/MCPTransport.swift` | `Bundle.main`, `FileHandle`, `FileManager`, `Process`, `URL(fileURLWithPath`, `contentsOf:` | 23, 28, 44, 54, 58, 62, 67, 111, 169, 185, 196, 331 |
| `Nook/Managers/AIManager/Providers/AnthropicProvider.swift` | `Bundle.main` | 18 |
| `Nook/Managers/AIManager/Providers/GeminiProvider.swift` | `Bundle.main` | 14 |
| `Nook/Managers/AIManager/Providers/OllamaProvider.swift` | `Bundle.main` | 14 |
| `Nook/Managers/AIManager/Providers/OpenAICompatibleProvider.swift` | `Bundle.main` | 14 |
| `Nook/Managers/AIManager/Providers/OpenRouterProvider.swift` | `Bundle.main` | 14 |
| `Nook/Managers/AIManager/Tools/BrowserToolExecutor.swift` | `Bundle.main`, `rename` | 17, 632, 676 |
| `Nook/Managers/AIManager/Tools/BrowserTools.swift` | `rename` | 174 |
| `Nook/Managers/AuthenticationManager/BasicAuthCredentialStore.swift` | `SecItemAdd`, `SecItemCopyMatching`, `SecItemDelete`, `SecItemUpdate` | 54, 90, 91, 95, 118 |
| `Nook/Managers/BrowserManager/AlborChromeImport.swift` | `FileManager`, `NSAppleScript`, `NSRunningApplication`, `contentsOf:`, `homeDirectoryForCurrentUser`, `sqlite3_open_v2`, `temporaryDirectory` | 34, 37, 40, 47, 49, 65, 68, 70, 81, 111, 112, 113, 115, 138, 157, 166, 255, 283, 302 |
| `Nook/Managers/BrowserManager/AlborSafariImport.swift` | `FileManager`, `NSAppleScript`, `NSRunningApplication`, `URL(fileURLWithPath`, `contentsOf:`, `homeDirectoryForCurrentUser`, `sqlite3_open_v2`, `temporaryDirectory` | 49, 54, 59, 60, 71, 72, 78, 79, 82, 165, 234, 252, 262 |
| `Nook/Managers/BrowserManager/BrowserManager+ActivePage.swift` | `NSPasteboard` | 155, 156 |
| `Nook/Managers/BrowserManager/BrowserManager+Import.swift` | `.write(to`, `Bundle.main`, `rename` | 22, 127, 153 |
| `Nook/Managers/BrowserManager/BrowserManager+NookWeb.swift` | `NSOpenPanel`, `WKDownload` | 49, 350 |
| `Nook/Managers/BrowserManager/BrowserManager+Tweaks.swift` | `Bundle.main` | 19 |
| `Nook/Managers/BrowserManager/BrowserManager+UI.swift` | `NSPasteboard`, `NSSharingServicePicker` | 100, 101, 110 |
| `Nook/Managers/BrowserManager/BrowserManager.swift` | `Bundle.main`, `FileManager`, `LSSetDefaultHandlerForURLScheme`, `ModelContainer`, `URL(fileURLWithPath`, `UserDefaults`, `applicationSupportDirectory` | 26, 30, 47, 48, 49, 66, 79, 117, 197, 238, 296, 316, 317, 430, 676, 1357, 1361, 1362 |
| `Nook/Managers/CacheManager/CacheManager.swift` | `WKWebsiteDataStore` | 17, 24, 25, 31, 67, 73, 79, 81, 88, 93, 96, 102, 137, 160, 170, 199, 209, 213 |
| `Nook/Managers/CookieManager/CookieManager.swift` | `WKWebsiteDataStore` | 16, 23, 24, 30 |
| `Nook/Managers/DevMCPServer/DevMCPFiles.swift` | `.write(to`, `FileHandle`, `FileManager`, `downloadsDirectory` | 18, 32, 42, 146, 168, 171, 190, 193 |
| `Nook/Managers/DevMCPServer/DevMCPServer.swift` | `.write(to`, `Bundle.main`, `FileHandle`, `FileManager`, `NWListener`, `Process`, `UserDefaults`, `applicationSupportDirectory`, `contentsOf:` | 28, 35, 44, 50, 51, 96, 164, 172, 178, 551, 553, 558, 572, 580, 633, 659, 839, 904, 905 |
| `Nook/Managers/DialogManager/DialogManager.swift` | `NSSound` | 57 |
| `Nook/Managers/DownloadManager/DownloadHistoryStore.swift` | `.write(to`, `Bundle.main`, `FileManager`, `applicationSupportDirectory`, `contentsOf:` | 64, 65, 74, 77, 90, 91 |
| `Nook/Managers/DownloadManager/DownloadManager.swift` | `.write(to`, `DistributedNotificationCenter`, `FileManager`, `NSItemProvider`, `NSSavePanel`, `NSScreen`, `NSWorkspace`, `URL(fileURLWithPath`, `WKDownload`, `contentsOf:`, `downloadsDirectory` | 52, 131, 160, 183, 224, 244, 246, 269, 275, 276, 341, 386, 431, 539, 540, 542, 578, 595, 628, 661, 666, 678, 727, 746, 753, 758, 759, 844, 862, 872 |
| `Nook/Managers/ExtensionManager/BitwardenBiometricHandler.swift` | `LAContext`, `SecItemCopyMatching` | 122, 158, 174, 195, 216 |
| `Nook/Managers/ExtensionManager/ExtensionBridge.swift` | `NSScreen` | 76 |
| `Nook/Managers/ExtensionManager/ExtensionCompatIdentity.swift` | `Process` | 190 |
| `Nook/Managers/ExtensionManager/ExtensionCompatIdle.swift` | `CGEventSource`, `CGEventType`, `DistributedNotificationCenter` | 29, 138, 147 |
| `Nook/Managers/ExtensionManager/ExtensionCompatPatcher.swift` | `.write(to`, `FileManager`, `contentsOf:` | 41, 43, 69, 78, 88, 138, 180, 184, 193, 198, 272, 273 |
| `Nook/Managers/ExtensionManager/ExtensionCompatSidePanel.swift` | `UserDefaults` | 37, 43 |
| `Nook/Managers/ExtensionManager/ExtensionManager+Compat.swift` | `UNUserNotificationCenter`, `URL(fileURLWithPath`, `contentsOf:` | 24, 44, 155, 166 |
| `Nook/Managers/ExtensionManager/ExtensionManager+Delegate.swift` | `FileManager`, `NSPasteboard`, `Process`, `URL(fileURLWithPath`, `loadFileURL` | 481, 482, 494, 570, 592, 606, 674, 675, 684, 835, 915, 917 |
| `Nook/Managers/ExtensionManager/ExtensionManager+ExternallyConnectable.swift` | `.write(to`, `Bundle.main`, `contentsOf:` | 583, 584, 589, 590, 606, 995, 997, 1013 |
| `Nook/Managers/ExtensionManager/ExtensionManager+Installation.swift` | `.write(to`, `FileManager`, `NSOpenPanel`, `Process`, `URL(fileURLWithPath`, `applicationSupportDirectory`, `contentsOf:`, `homeDirectoryForCurrentUser` | 92, 94, 106, 116, 253, 266, 271, 359, 370, 619, 625, 626, 650, 666, 676, 704, 716, 760, 827, 926, 930, 931, 952, 968, 1017, 1107, 1112, 1113, 1138, 1160, 1163, 1184, 1185, 1209, 1210, 1211, 1222, 1232, 1274, 1310, 1311, 1336 |
| `Nook/Managers/ExtensionManager/ExtensionManager+Migration.swift` | `Bundle.main`, `FileManager`, `URL(fileURLWithPath`, `UserDefaults` | 54, 79, 84, 132, 135, 136, 138, 149, 165, 183 |
| `Nook/Managers/ExtensionManager/ExtensionManager+Updates.swift` | `UserDefaults` | 23 |
| `Nook/Managers/ExtensionManager/ExtensionManager.swift` | `FileManager`, `ModelContainer`, `UserDefaults`, `WKWebsiteDataStore`, `applicationSupportDirectory` | 72, 116, 124, 170, 188, 192, 193, 195, 197 |
| `Nook/Managers/ExtensionManager/ExtensionNotificationCenter.swift` | `UNNotification`, `UNNotificationAction`, `UNNotificationCategory`, `UNNotificationDefaultActionIdentifier`, `UNNotificationDismissActionIdentifier`, `UNNotificationPresentationOptions`, `UNNotificationRequest`, `UNNotificationResponse`, `UNUserNotificationCenter` | 17, 29, 50, 74, 76, 85, 86, 91, 98, 99 |
| `Nook/Managers/ExtensionManager/ExtensionPackageOrigin.swift` | `contentsOf:` | 64 |
| `Nook/Managers/ExtensionManager/ExtensionPopupWindow.swift` | `NSScreen` | 74, 97 |
| `Nook/Managers/ExtensionManager/ExtensionSetRegistry.swift` | `Bundle.main`, `FileManager`, `UserDefaults`, `WKWebsiteDataStore` | 194, 195, 207, 208, 209, 210, 214, 215, 217, 227, 228 |
| `Nook/Managers/ExtensionManager/NativeMessagingHandler.swift` | `FileHandle`, `FileManager`, `Process`, `URL(fileURLWithPath`, `contentsOf:`, `homeDirectoryForCurrentUser` | 38, 39, 86, 93, 161, 168, 261, 262, 267, 271, 289, 316, 323, 324 |
| `Nook/Managers/ExtensionManager/PopupUIDelegate.swift` | `NSPasteboard` | 31, 32 |
| `Nook/Managers/ExternalMiniWindowManager/ExternalMiniWindowManager.swift` | `NSScreen`, `NSSharingServicePickerToolbarItem`, `NSSharingServicePickerToolbarItemDelegate` | 136, 244, 277, 281 |
| `Nook/Managers/ImportManager/Dia.swift` | `contentsOf:` | 83, 106, 108 |
| `Nook/Managers/ImportManager/ImportManager.swift` | `FileManager`, `URL(fileURLWithPath`, `contentsOf:`, `contentsOfFile:` | 16, 18, 21, 25, 39, 43, 55, 59, 67, 77, 79, 89, 115, 119 |
| `Nook/Managers/ImportManager/Safari.swift` | `FileManager`, `contentsOf:` | 69, 80, 107, 125, 132, 141, 227 |
| `Nook/Managers/KeyboardShortcutManager/KeyboardShortcutManager.swift` | `UserDefaults` | 18 |
| `Nook/Managers/KeyboardShortcutManager/WebsiteShortcutDetector.swift` | `UserDefaults` | 54 |
| `Nook/Managers/LookupManager/LookupManager.swift` | `Bundle.main` | 20 |
| `Nook/Managers/LookupManager/LookupPipeline.swift` | `.write(to`, `FileManager` | 379, 380, 463, 473, 478 |
| `Nook/Managers/LookupManager/LookupReader.swift` | `Bundle.main` | 18 |
| `Nook/Managers/LookupManager/OnDeviceLookupModel.swift` | `Bundle.main` | 22 |
| `Nook/Managers/TabOrganizerManager/TabOrganizationApplier.swift` | `Bundle.main`, `rename` | 23, 69, 70, 71 |
| `Nook/Managers/TabOrganizerManager/TabOrganizerManager.swift` | `Bundle.main`, `rename` | 24, 188, 192, 200, 201, 205, 209 |
| `Nook/Managers/ZoomManager/ZoomManager.swift` | `UserDefaults` | 22, 50 |
| `Nook/Models/AI/AIKeychainStorage.swift` | `SecItemAdd`, `SecItemCopyMatching`, `SecItemDelete`, `SecItemUpdate` | 44, 77, 78, 83, 105 |
| `Nook/Models/Extension/ExtensionModels.swift` | `NSWorkspace`, `URL(fileURLWithPath` | 134, 219 |
| `Nook/Models/KeyboardShortcut/WebsiteShortcutRegistry.swift` | `UserDefaults` | 457, 460, 463 |
| `Nook/Models/Legacy/LegacyTabImport.swift` | `rename` | 70 |
| `Nook/Models/Space/SpaceGradient.swift` | `contentsOf:` | 197 |
| `Nook/Utils/ExtensionUtils.swift` | `contentsOf:` | 35 |
| `Nook/Utils/PasteboardTypes.swift` | `NSPasteboard` | 5 |
| `Nook/Utils/WebKit/FocusableWKWebView.swift` | `.write(to`, `FileManager`, `NSSavePanel`, `UNNotificationRequest`, `UNUserNotificationCenter`, `WKDownload`, `loadFileURL`, `temporaryDirectory` | 81, 82, 284, 304, 313, 334, 343, 429, 510, 515, 541, 550 |
| `Nook/Utils/WebKit/WebContextMenu.swift` | `NSPasteboard` | 187, 188, 213, 214, 227, 228, 232, 233 |
| `Nook/Utils/WebStoreDownloader.swift` | `.write(to`, `FileManager`, `temporaryDirectory` | 93, 95, 173, 174 |
| `Onboarding/Stages/AlborSetupStages.swift` | `AppStorage`, `rename` | 139, 294 |
| `Onboarding/Stages/ChromeImportFlow.swift` | `NSOpenPanel`, `NSWorkspace` | 82, 179 |
| `Onboarding/Stages/ImportStage.swift` | `NSWorkspace` | 67, 81 |
| `Onboarding/Stages/SafariImportFlow.swift` | `FileManager`, `NSItemProvider`, `NSOpenPanel` | 347, 359, 377 |
| `Onboarding/Stages/SafariProfilesFlow.swift` | `NSOpenPanel`, `NSWorkspace` | 86, 191 |
| `Packages/NookBlocker/Sources/NookBlocker/AdvancedRulesEngine.swift` | `Bundle.main`, `contentsOf:` | 21, 133, 217 |
| `Packages/NookBlocker/Sources/NookBlocker/BlockerEngine.swift` | `.write(to`, `Bundle.main`, `FileManager`, `applicationSupportDirectory`, `contentsOf:` | 25, 107, 108, 115, 127, 142, 143 |
| `Packages/NookBlocker/Sources/NookBlocker/ContentBlockerManager.swift` | `Bundle.main` | 22 |
| `Packages/NookBlocker/Sources/NookBlocker/ContentRuleListCompiler.swift` | `.write(to`, `Bundle.main`, `FileManager`, `UserDefaults`, `applicationSupportDirectory`, `contentsOf:` | 21, 42, 43, 129, 162, 185, 193, 199, 219, 220, 221, 222, 226, 227, 228 |
| `Packages/NookBlocker/Sources/NookBlocker/FilterListManager.swift` | `.write(to`, `Bundle.main`, `FileHandle`, `FileManager`, `applicationSupportDirectory`, `contentsOf:` | 104, 111, 112, 122, 123, 145, 198, 240, 241, 246, 263, 272, 287, 290, 291, 342, 349, 433, 438 |
| `Packages/NookBlocker/Sources/NookBlocker/RustContentBlockingConverter.swift` | `Bundle.main` | 16 |
| `Packages/NookBlocker/Sources/NookBlocker/ScriptletResources.swift` | `Bundle.main`, `contentsOf:` | 21, 33 |
| `Packages/NookBlocker/Sources/NookBlocker/TrackingParamStripper.swift` | `contentsOf:` | 61 |
| `Packages/NookDesign/Sources/NookDesign/NookDesign.swift` | `Process`, `UserDefaults` | 152, 198, 201 |
| `Packages/NookDesign/Sources/NookDesign/View+Surface.swift` | `AppStorage` | 117 |
| `Packages/NookSettings/Sources/NookSettings/AlborAgent.swift` | `SecItemAdd`, `SecItemCopyMatching`, `SecItemDelete`, `SecItemUpdate`, `UserDefaults` | 65, 67, 71, 97, 100, 116, 122, 124, 129, 131, 132, 137, 138, 139, 140 |
| `Packages/NookSettings/Sources/NookSettings/AlborPrefs.swift` | `FileManager`, `URL(fileURLWithPath`, `UserDefaults`, `downloadsDirectory` | 117, 122, 154, 155, 157 |
| `Packages/NookSettings/Sources/NookSettings/BoostStore.swift` | `.write(to`, `Bundle.main`, `FileManager`, `applicationSupportDirectory`, `contentsOf:` | 22, 23, 30, 34, 35, 47, 48 |
| `Packages/NookSettings/Sources/NookSettings/NookSettingsService.swift` | `UserDefaults` | 17 |
| `Packages/NookTabsCore/Sources/NookTabsCore/Archive.swift` | `contentsOf:` | 109 |
| `Packages/NookTabsCore/Sources/NookTabsCore/OrderKey.swift` | `contentsOf:` | 68 |
| `Packages/NookTabsCore/Sources/NookTabsCore/TabStore.swift` | `.write(to`, `FileManager`, `contentsOf:` | 83, 123, 124, 189, 194, 195, 219, 220, 236, 251, 252, 254, 263, 276, 281, 282, 293 |
| `Packages/NookTabsCore/Sources/NookTabsCore/TabTree+Changes.swift` | `rename` | 73 |
| `Packages/NookTabsCore/Sources/NookTabsCore/TabTree.swift` | `contentsOf:` | 95 |
| `Packages/NookTweaks/Sources/NookTweaks/FacebookTweaks.swift` | `Bundle.main` | 15 |
| `Packages/NookTweaks/Sources/NookTweaks/SiteRoutingManager.swift` | `Bundle.main` | 14 |
| `Packages/NookTweaks/Sources/NookTweaks/SocialImageTweaks.swift` | `Bundle.main`, `contentsOf:` | 15, 36 |
| `Packages/NookTweaks/Sources/NookTweaks/SponsorBlockManager.swift` | `Bundle.main`, `contentsOf:` | 16, 54 |
| `Packages/NookTweaks/Sources/NookTweaks/YouTubeTweaks.swift` | `Bundle.main`, `contentsOf:` | 15, 49 |
| `Packages/NookUI/Sources/NookUI/ContextMenus/TabContextMenu.swift` | `rename` | 242 |
| `Packages/NookUI/Sources/NookUI/Rows/AlborFolderColor.swift` | `UserDefaults` | 70, 82 |
| `Packages/NookUI/Sources/NookUI/Rows/ItemFavicon.swift` | `AppStorage` | 41 |
| `Packages/NookUI/Sources/NookUI/Rows/PinnedTabView.swift` | `AppStorage` | 33, 76 |
| `Packages/NookUI/Sources/NookUI/Rows/SpaceTab.swift` | `AppStorage`, `rename` | 20, 21, 22, 336 |
| `Packages/NookUI/Sources/NookUI/Rows/TabFolderView.swift` | `rename` | 192 |
| `Packages/NookUI/Sources/NookUI/Settings/AlborAgentConnect.swift` | `NSWorkspace` | 86, 191, 192 |
| `Packages/NookUI/Sources/NookUI/Settings/Appearance.swift` | `AppStorage` | 46, 47, 48, 49, 50, 51, 53, 54, 55, 57, 58, 59, 60, 61, 62, 63, 64, 65, 67, 68, 69, 70, 71, 72, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 85, 86 |
| `Packages/NookUI/Sources/NookUI/Settings/Boosts.swift` | `FileDocument`, `FileWrapper`, `contentsOf:`, `startAccessingSecurityScopedResource` | 119, 122, 131, 640, 645 |
| `Packages/NookUI/Sources/NookUI/Settings/General.swift` | `AppStorage`, `NSOpenPanel`, `URL(fileURLWithPath` | 19, 261, 262, 263, 264, 265, 288, 289, 306, 321, 322, 356, 357, 375, 436 |
| `Packages/NookUI/Sources/NookUI/Spaces/SpaceThemeBackground.swift` | `AppStorage` | 27, 28, 29 |
| `Packages/NookWeb/Sources/MuteableWKWebView/SearchSymbol.m` | `NSFileHandle`, `NSTask` | 17, 26, 29, 43 |
| `Packages/NookWeb/Sources/NookWeb/AlborBookmarks.swift` | `.write(to`, `Bundle.main`, `FileManager`, `UserDefaults`, `applicationSupportDirectory`, `contentsOf:`, `rename` | 44, 53, 60, 61, 128, 233, 234 |
| `Packages/NookWeb/Sources/NookWeb/AlborFolderSync.swift` | `.write(to`, `Bundle.main`, `FileManager`, `URL(fileURLWithPath`, `UserDefaults`, `unlink` | 47, 55, 74, 81, 87, 88, 91, 104, 105, 107, 109, 110, 134, 148, 149, 150, 154, 156, 163, 167, 223, 225, 229, 249, 254, 266, 286, 293, 353, 359, 360, 385 |
| `Packages/NookWeb/Sources/NookWeb/AlborForms.swift` | `LAContext`, `NSSound` | 85, 95 |
| `Packages/NookWeb/Sources/NookWeb/AlborNavigationPolicy.swift` | `UserDefaults` | 8, 13, 17 |
| `Packages/NookWeb/Sources/NookWeb/AlborPageScripts.swift` | `UserDefaults` | 25 |
| `Packages/NookWeb/Sources/NookWeb/AlborPasswordStore.swift` | `SecItemAdd`, `SecItemCopyMatching`, `SecItemDelete`, `SecItemUpdate` | 52, 76, 90, 99, 113 |
| `Packages/NookWeb/Sources/NookWeb/AlborQueryMemory.swift` | `.write(to`, `Bundle.main`, `FileManager`, `applicationSupportDirectory`, `contentsOf:` | 39, 46, 47, 148, 149 |
| `Packages/NookWeb/Sources/NookWeb/AlborSiteSearchLearner.swift` | `UserDefaults` | 37, 44, 78 |
| `Packages/NookWeb/Sources/NookWeb/AlborSyncSeal.swift` | `Bundle.main`, `Darwin.open`, `FileHandle`, `SecItemAdd`, `SecItemCopyMatching`, `fstat` | 82, 84, 87, 98, 109, 117 |
| `Packages/NookWeb/Sources/NookWeb/AlborWebCryptoKey.swift` | `Bundle.main`, `Darwin.read`, `Darwin.write`, `FileManager`, `SecItemCopyMatching`, `WKWebsiteDataStore`, `applicationSupportDirectory`, `fstat` | 29, 30, 34, 37, 42, 84, 98, 111, 115, 123, 131 |
| `Packages/NookWeb/Sources/NookWeb/BrowserConfig.swift` | `Bundle.main`, `Process`, `WKWebsiteDataStore`, `contentsOfFile:` | 22, 27, 148, 149 |
| `Packages/NookWeb/Sources/NookWeb/BrowserPerformance.swift` | `Bundle.main`, `Process` | 8, 17, 21, 37 |
| `Packages/NookWeb/Sources/NookWeb/BrowserProcessPool+macOS.swift` | `Process`, `dlopen` | 16, 18, 19, 24, 33, 42 |
| `Packages/NookWeb/Sources/NookWeb/DevTools/DevCapture.swift` | `Process` | 36 |
| `Packages/NookWeb/Sources/NookWeb/DevTools/PageSession+DevTools.swift` | `Process` | 155, 156 |
| `Packages/NookWeb/Sources/NookWeb/FaviconCache.swift` | `.write(to`, `FileManager`, `cachesDirectory`, `contentsOf:` | 32, 34, 88, 110, 123, 124, 131, 158, 176 |
| `Packages/NookWeb/Sources/NookWeb/HistoryManager.swift` | `Bundle.main` | 143 |
| `Packages/NookWeb/Sources/NookWeb/HistoryTextIndex.swift` | `Bundle.main`, `FileManager`, `URL(fileURLWithPath`, `sqlite3_open_v2` | 21, 71, 108, 112 |
| `Packages/NookWeb/Sources/NookWeb/Lookup/LookupStore.swift` | `.write(to`, `FileManager`, `contentsOf:` | 55, 56, 57, 61, 67, 74, 77 |
| `Packages/NookWeb/Sources/NookWeb/PageSession+AlborStorageAccess+macOS.swift` | `UserDefaults`, `WKWebsiteDataStore` | 21, 24, 28, 29, 33, 35, 36, 44, 48, 55, 70 |
| `Packages/NookWeb/Sources/NookWeb/PageSession+Navigation.swift` | `Bundle.main`, `NSWorkspace`, `Process`, `WKDownload` | 237, 240, 241, 243, 244, 246, 264, 265, 272, 460, 466, 481, 482, 686, 699 |
| `Packages/NookWeb/Sources/NookWeb/PageSession+PDF+macOS.swift` | `.write(to`, `FileManager`, `NSWorkspace`, `temporaryDirectory` | 50, 55, 56, 58, 62 |
| `Packages/NookWeb/Sources/NookWeb/PageSession+Translate.swift` | `contentsOf:` | 25 |
| `Packages/NookWeb/Sources/NookWeb/PageSession.swift` | `Bundle.main`, `Process`, `loadFileURL` | 28, 189, 190, 630 |
| `Packages/NookWeb/Sources/NookWeb/PageSessionDelegate.swift` | `WKDownload` | 32 |
| `Packages/NookWeb/Sources/NookWeb/Platform.swift` | `NSWorkspace`, `Process` | 68, 73, 78, 197 |
| `Packages/NookWeb/Sources/NookWeb/Profile.swift` | `.write(to`, `Bundle.main`, `FileManager`, `WKWebsiteDataStore`, `contentsOf:` | 23, 51, 62, 123, 145, 180, 206, 217, 218, 220, 223 |
| `Packages/NookWeb/Sources/NookWeb/Quarantine.swift` | `fgetxattr`, `fsetxattr`, `fstat` | 22, 24, 27 |
| `Packages/NookWeb/Sources/NookWeb/TabsController+Intents.swift` | `rename` | 592, 594, 609 |
| `Packages/NookWeb/Sources/NookWeb/TabsController+LiveFolders.swift` | `rename` | 115 |
| `Packages/NookWeb/Sources/NookWeb/TabsController.swift` | `Bundle.main`, `FileManager`, `URL(fileURLWithPath`, `UserDefaults`, `applicationSupportDirectory` | 74, 106, 108, 111, 112, 186 |
| `Packages/NookWeb/Sources/NookWeb/WKWebView+Print+macOS.swift` | `NSPrintOperation` | 33, 36, 52 |
