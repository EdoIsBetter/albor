// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+Protection.swift
//  Nook
//

import WebKit
import NookSettings

extension PageSession {
    /// Enhanced fingerprinting protection unless it was turned off for the current site.
    public var usesEnhancedFingerprintingProtection: Bool {
        enhancedFingerprintingProtectionOffHost == nil && enhancedFingerprintingProtectionApplies
    }

    public var enhancedFingerprintingProtectionApplies: Bool {
        controller?.settings.enhancedFingerprintingProtection.applies(inPrivateWindow: isPrivate) == true
    }

    public var removesTrackingFromLinks: Bool {
        controller?.settings.removeTrackingFromLinks.applies(inPrivateWindow: isPrivate) == true
    }

    public func reloadWithoutEnhancedFingerprintingProtection() {
        enhancedFingerprintingProtectionOffHost = url.host
        refresh()
    }

    public func reloadWithEnhancedFingerprintingProtection() {
        enhancedFingerprintingProtectionOffHost = nil
        refresh()
    }

    func applyProtection(to preferences: WKWebpagePreferences, for url: URL) {
        // Never disable device-wide Lockdown Mode.
        // Pop-ups can inherit a strict configuration even after it was switched off.
        preferences.isLockdownModeEnabled = strictProtection || WKWebpagePreferences().isLockdownModeEnabled
        // A background agent cannot consent to a downgrade for the user.
        if isAgentPage || asksBeforeHTTP(url) {
            preferences.preferredHTTPSNavigationPolicy = .errorOnFailure
        } else if AlborNavigationPolicy.httpsOnly && url.scheme == "http" {
            preferences.preferredHTTPSNavigationPolicy = .keepAsRequested
        } else if url.scheme == "https", controller?.settings.warnBeforeHTTP != false {
            // A device or an allowed site that fails over HTTPS: Albor's error page, not WebKit's warning.
            preferences.preferredHTTPSNavigationPolicy = .errorOnFailure
        } else if AlborNavigationPolicy.isAllowed(url) {
            preferences.preferredHTTPSNavigationPolicy = .keepAsRequested
        } else {
            // On this network the prompt in decidePolicyFor asks first; it reads this policy.
            preferences.preferredHTTPSNavigationPolicy = controller?.settings.warnBeforeHTTP == false
                ? .automaticFallbackToHTTP : .userMediatedFallbackToHTTP
        }
        guard let settings = controller?.settings else { return }
        if let host = enhancedFingerprintingProtectionOffHost, host != url.host { enhancedFingerprintingProtectionOffHost = nil }
        preferences.setAdvancedPrivacyProtections(
            enhancedFingerprinting: usesEnhancedFingerprintingProtection,
            linkFiltering: removesTrackingFromLinks
        )
        appliedAutoplay = settings.autoplay(for: url.host)   // Albor
        // A site with no Auto-Play choice keeps the configuration's rule, which limits nothing.
        if let policy = settings.autoplay(for: url.host).webKitPolicy { preferences.setAutoplayPolicy(policy) }
        // Albor: Settings › Browsing › Videos wait for a click, for sites without their own choice.
        else if AlborPrefs.videosWaitForClick,
                url.host().map({ settings.sitePermissions[SitePermissionRecord.key(for: $0)]?.autoplay }) ?? nil == nil {
            preferences.setAutoplayPolicy(SiteAutoplay.never.albor_webKitPolicy)
        }
    }
}

extension SiteAutoplay {
    /// Albor: the same mapping, for the default above.
    var albor_webKitPolicy: Int { webKitPolicy ?? 3 }

    /// `_WKWebsiteAutoplayPolicy`: 2 lets only silent media start, 3 lets none.
    fileprivate var webKitPolicy: Int? {
        switch self {
        case .allowAll: return nil
        case .stopMediaWithSound: return 2
        case .never: return 3
        }
    }
}

extension WKWebpagePreferences {
    fileprivate func setAutoplayPolicy(_ policy: Int) {
        let setter = NSSelectorFromString("_setAutoplayPolicy:")
        guard responds(to: setter) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
        unsafeBitCast(method(for: setter), to: Setter.self)(self, setter, policy)
    }

    /// Safari's Advanced Tracking and Fingerprinting Protection, in two parts. WebKit names the
    /// option bits after unrelated features: `EnhancedTelemetry` is enhanced fingerprinting protection,
    /// `RequestValidation` enhanced network privacy and `SanitizeLookalikeCharacters` link filtering.
    fileprivate func setAdvancedPrivacyProtections(enhancedFingerprinting: Bool, linkFiltering: Bool) {
        let getter = NSSelectorFromString("_networkConnectionIntegrityPolicy")
        let setter = NSSelectorFromString("_setNetworkConnectionIntegrityPolicy:")
        guard responds(to: getter), responds(to: setter) else { return }
        let baseline: UInt = 1 << 0
        let enhancedTelemetry: UInt = 1 << 6
        let requestValidation: UInt = 1 << 7
        let sanitizeLookalikeCharacters: UInt = 1 << 8
        let enhancedFingerprintingBits = baseline | enhancedTelemetry | requestValidation

        typealias Getter = @convention(c) (AnyObject, Selector) -> UInt
        typealias Setter = @convention(c) (AnyObject, Selector, UInt) -> Void
        var policy = unsafeBitCast(method(for: getter), to: Getter.self)(self, getter)
        policy &= ~(enhancedFingerprintingBits | sanitizeLookalikeCharacters)
        if enhancedFingerprinting { policy |= enhancedFingerprintingBits }
        if linkFiltering { policy |= sanitizeLookalikeCharacters }
        unsafeBitCast(method(for: setter), to: Setter.self)(self, setter, policy)
    }
}
