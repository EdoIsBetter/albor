// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionPermissionView.swift
//  Nook
//
//  Created for WKWebExtension permission management
//

import SwiftUI
import NookDesign
import NookUI
import WebKit

struct ExtensionPermissionView: View {
    let extensionName: String
    let requestedPermissions: [String]
    let optionalPermissions: [String]
    let requestedHostPermissions: [String]
    let optionalHostPermissions: [String]
    var isRuntimeRequest: Bool = false
    var isUpdate: Bool = false
    var source: ExtensionSource? = nil
    var version: String = ""
    var replacing: InstalledExtension? = nil
    let onGrant: () -> Void
    let onDeny: () -> Void
    let extensionLogo: NSImage

    
    /// Albor brand v2: Albor's tile, an arrow, the extension in a soft tile; a clear title; the
    /// permissions in one soft card; Cancel as a soft button and the main action in the space
    /// colour. 24 around, 16 between groups.
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Image("nook-logo-1024")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                AlborIcon(.back, size: 20)
                    .foregroundStyle(.tertiary)
                Image(nsImage: extensionLogo)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .frame(width: 56, height: 56)
                    .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.control))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if replacing == nil, let source {
                    Text(source.consentLine)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary.opacity(0.62))
                }
            }

            if let replacing, let source {
                switchDetails(from: replacing, to: source)
            }

            VStack(alignment: .leading, spacing: 8) {
                if !(requestedPermissions.isEmpty && requestedHostPermissions.isEmpty) {
                    Text("It can")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.62))
                }
                ViewThatFits(in: .vertical) {
                    lines
                    ScrollView { lines }.scrollIndicators(.visible)
                }
                // Without fixedSize the frame takes all 240 pt it is offered and a short list floats in it.
                .frame(maxHeight: 240)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.control))

            HStack(spacing: 8) {
                Button("Cancel") { onDeny() }
                    .buttonStyle(AlborSecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(grantTitle) { onGrant() }
                    .buttonStyle(AlborPrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(24)
    }

    private var lines: ExtensionConsentLines {
        ExtensionConsentLines(permissions: requestedPermissions, hosts: requestedHostPermissions)
    }

    private func switchDetails(from old: InstalledExtension, to new: ExtensionSource) -> some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            Grid(alignment: .leading, horizontalSpacing: NookDesign.Spacing.lg, verticalSpacing: NookDesign.Spacing.xs) {
                GridRow {
                    Text("Now").foregroundStyle(.secondary)
                    Text(old.source.summary(version: old.version))
                }
                GridRow {
                    Text("After").foregroundStyle(.secondary)
                    Text(new.summary(version: version))
                }
            }
            .font(NookDesign.Font.label)

            Text("\(extensionName)'s data in Albor doesn't carry over, so you may need to sign in to \(extensionName) again. The \(old.source.versionName) version is removed once the \(new.versionName) version is installed.")
                .font(NookDesign.Font.bodyRegular)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var grantTitle: String {
        if isRuntimeRequest { return "Allow" }
        if replacing != nil { return "Switch" }
        return isUpdate ? "Update" : "Add Extension"
    }

    private var title: String {
        if isRuntimeRequest { return "\"\(extensionName)\" wants additional permissions" }
        if replacing != nil, let source { return "Switch \"\(extensionName)\" to the \(source.versionName) version?" }
        if isUpdate { return "The new version of \"\(extensionName)\" needs more permissions" }
        return "Add the \"\(extensionName)\" extension to Albor?"
    }
}

/// The permission and site-access lines of the consent sheet. An import list shows the same
/// lines under each row.
struct ExtensionConsentLines: View {
    let permissions: [String]
    let hosts: [String]
    var font: SwiftUI.Font = .system(size: 13)
    var spacing: CGFloat = 8

    var body: some View {
        if permissions.isEmpty && hosts.isEmpty {
            Text("It does not request any special permissions.")
                .font(font)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: spacing) {
                // Albor: readable on glass (primary ink), a small dot per line.
                if let hostLine { line(hostLine) }
                ForEach(permissions, id: \.self) { permission in line(Self.description(of: permission)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(.primary.opacity(0.4)).frame(width: 4, height: 4).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
            Text(text).font(font).foregroundStyle(.primary.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// One line summarizing site access, Chrome-style.
    private var hostLine: String? {
        guard !hosts.isEmpty else { return nil }
        let names = hosts.map { pattern -> String in
            guard let range = pattern.range(of: "://") else { return pattern }
            let host = String(pattern[range.upperBound...].prefix { $0 != "/" })
            // `file:///*` has no host; the pattern itself says what it covers.
            return host.isEmpty ? pattern : host
        }
        if hosts.contains("<all_urls>") || names.contains("*") {
            return "Read and change all your data on all websites"
        }
        let unique = Array(Set(names)).sorted()
        let shown = unique.prefix(5).joined(separator: ", ")
        let more = unique.count > 5 ? " and \(unique.count - 5) more" : ""
        return "Read and change your data on \(shown)\(more)"
    }

    static func description(of permission: String) -> String {
        switch permission {
        case "storage":
            return "Store and retrieve data locally"
        case "activeTab":
            return "Access the currently active tab when you click the extension"
        case "tabs":
            return "Access basic information about all tabs"
        case "bookmarks":
            return "Read and modify your bookmarks"
        case "history":
            return "Access your browsing history"
        case "cookies":
            return "Access cookies for websites"
        case "webNavigation":
            return "Monitor and analyze web page navigation"
        case "scripting":
            return "Inject scripts into web pages"
        case "notifications":
            return "Display notifications"
        case "nativeMessaging":
            return "Communicate with cooperating native applications"
        case "clipboardRead":
            return "Read data you copy and paste"
        case "clipboardWrite":
            return "Modify data you copy and paste"
        case "webRequest", "declarativeNetRequest", "declarativeNetRequestWithHostAccess":
            return "Block or modify network requests"
        case "downloads":
            return "Manage your downloads"
        case "contextMenus", "menus":
            return "Add items to context menus"
        case "unlimitedStorage":
            return "Store an unlimited amount of data"
        case "management":
            return "See your other installed extensions"
        case "identity":
            return "Sign you in to web services, sometimes in the background"
        case "idle":
            return "See when you are away from your Mac"
        case "offscreen":
            return "Run a hidden page in the background"
        case "sidePanel":
            return "Open a panel of its own"
        case "alarms", "i18n", "runtime", "commands", "action":
            return "Run in the background and respond to browser events"
        default:
            return "Access \(permission) functionality"
        }
    }
}

extension ExtensionPermissionView {
    init(consent: InstallConsent, onGrant: @escaping () -> Void, onDeny: @escaping () -> Void) {
        self.init(
            extensionName: consent.name,
            requestedPermissions: consent.permissions,
            optionalPermissions: [],
            requestedHostPermissions: consent.hosts,
            optionalHostPermissions: [],
            isUpdate: consent.isUpdate,
            source: consent.source,
            version: consent.version,
            replacing: consent.replacing,
            onGrant: onGrant,
            onDeny: onDeny,
            extensionLogo: consent.logo
        )
    }
}

#Preview {
    ExtensionPermissionView(
        extensionName: "Sample Extension",
        requestedPermissions: ["storage", "activeTab", "tabs"],
        optionalPermissions: ["notifications"],
        requestedHostPermissions: ["https://*.google.com/*"],
        optionalHostPermissions: ["https://github.com/*"],
        onGrant: { },
        onDeny: { },
        extensionLogo: NSImage(imageLiteralResourceName: "nook-logo-1024")
    )
}
