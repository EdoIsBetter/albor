// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWebmail.swift
//  Albor
//
//  Email links open in your webmail (Settings › General, the Search benchmark's "Email links
//  open in"): a mailto: link becomes the webmail's new message, in a tab, with the address,
//  subject and text filled in. Off, mailto: goes to the Mac's mail app as before.
//

import Foundation
import NookSettings

public enum AlborWebmail: String, CaseIterable, Sendable {
    case gmail, outlook

    public var title: String {
        switch self {
        case .gmail: "Gmail"
        case .outlook: "Outlook.com"
        }
    }

    /// The chosen webmail's compose page for a mailto: link, or nil to use the mail app.
    public static func composeURL(for mailto: URL) -> URL? {
        guard mailto.scheme?.lowercased() == "mailto", let service = AlborWebmail(rawValue: AlborPrefs.webmail) else { return nil }
        let parts = URLComponents(url: mailto, resolvingAgainstBaseURL: false)
        let to = parts?.path.removingPercentEncoding ?? parts?.path ?? ""
        var fields: [String: String] = [:]
        for item in parts?.queryItems ?? [] { fields[item.name.lowercased()] = item.value ?? "" }
        var out: URLComponents
        switch service {
        case .gmail:
            out = URLComponents(string: "https://mail.google.com/mail/")!
            out.queryItems = [URLQueryItem(name: "view", value: "cm"), URLQueryItem(name: "fs", value: "1"),
                              URLQueryItem(name: "to", value: to)]
            if let v = fields["subject"] { out.queryItems?.append(URLQueryItem(name: "su", value: v)) }
            if let v = fields["body"] { out.queryItems?.append(URLQueryItem(name: "body", value: v)) }
            if let v = fields["cc"] { out.queryItems?.append(URLQueryItem(name: "cc", value: v)) }
            if let v = fields["bcc"] { out.queryItems?.append(URLQueryItem(name: "bcc", value: v)) }
        case .outlook:
            out = URLComponents(string: "https://outlook.live.com/mail/0/deeplink/compose")!
            out.queryItems = [URLQueryItem(name: "to", value: to)]
            for key in ["subject", "body", "cc", "bcc"] {
                if let v = fields[key] { out.queryItems?.append(URLQueryItem(name: key, value: v)) }
            }
        }
        return out.url
    }
}

public extension Notification.Name {
    /// Albor: open this URL (the object) in a new tab of the front window.
    static let alborOpenInNewTab = Notification.Name("AlborOpenInNewTab")
}
