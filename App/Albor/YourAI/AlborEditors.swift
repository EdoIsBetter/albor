// Licensed under GPL-3.0. See LICENSE.
//
//  AlborEditors.swift
//  Albor
//
//  Which addresses are a document open in an online editor, by exact host and path (AlborDocuments'
//  table). Foundation only, so it can be checked on its own.
//

import Foundation

/// One document of an online editor.
struct AlborEditorDocument: Equatable {
    /// "Google Docs": the card's second line.
    let service: String
    /// Service and document: query, fragment and /edit variations are the same one.
    let identity: String
    /// The tab's own address, without user info, and without a query unless the document needs it to open.
    let address: URL
}

enum AlborEditors {
    static func document(_ url: URL) -> AlborEditorDocument? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }
        let items = parts.queryItems ?? []
        func query(_ name: String) -> String? {
            items.first { $0.name.lowercased() == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        /// `keep`: the query names to keep; nil keeps all but sign-in tokens.
        func found(_ service: String, _ id: String, keep: Set<String>? = []) -> AlborEditorDocument? {
            parts.user = nil
            parts.password = nil
            parts.fragment = nil
            let kept = items.filter { item in
                keep.map { $0.contains(item.name) } ?? !item.name.lowercased().hasPrefix("access_token")
            }
            parts.queryItems = kept.isEmpty ? nil : kept
            guard let address = parts.url else { return nil }
            return AlborEditorDocument(service: service, identity: service + " " + id, address: address)
        }

        #if DEBUG
        // Test only: a page of one's own standing in for an editor (http://localhost:8799/fakedoc/<id>).
        if host == "localhost" || host == "127.0.0.1", path.count >= 2, path[0] == "fakedoc" {
            return found("Test Docs", path[1])
        }
        #endif

        switch host {
        case "docs.google.com":
            var path = path
            if path.count > 2, path[1] == "u" { path.removeSubrange(1...2) }   // another signed-in account
            let kinds = ["document": "Google Docs", "spreadsheets": "Google Sheets", "presentation": "Google Slides"]
            // "d/e/…" is a published copy, not the editor.
            guard path.count >= 3, let service = kinds[path[0]], path[1] == "d", path[2] != "e",
                  !["pub", "pubhtml", "preview", "embed"].contains(path.last ?? "") else { return nil }
            return found(service, path[2], keep: ["resourcekey"])
        case "notion.so", "www.notion.so", "app.notion.com":
            return notion(path, query("p")).flatMap { found("Notion", $0, keep: ["p"]) }
        case "www.icloud.com":
            let kinds = ["pages": "Pages", "numbers": "Numbers", "keynote": "Keynote"]
            guard path.count >= 2, let service = kinds[path[0]] else { return nil }
            return found(service, path[1])
        case "paper.dropbox.com":
            guard path.count >= 2, path[0] == "doc" else { return nil }
            // "<Title>--<id>": the title in it changes with the document's.
            return found("Dropbox Paper", path[1].components(separatedBy: "--").last ?? path[1])
        case "writer.zoho.com", "writer.zoho.eu", "writer.zoho.in":
            guard path.count >= 3, path[0] == "writer", path[1] == "open" else { return nil }
            return found("Zoho Writer", path[2])
        case "sheet.zoho.com", "sheet.zoho.eu", "sheet.zoho.in":
            guard path.count >= 3, path[0] == "sheet", path[1] == "open" else { return nil }
            return found("Zoho Sheet", path[2])
        default:
            break
        }

        if host.hasSuffix(".notion.site") {
            // A published page may have no id in its address.
            if let id = notion(path, query("p")) { return found("Notion", id, keep: ["p"]) }
            return path.isEmpty ? nil : found("Notion", host + "/" + path.joined(separator: "/"))
        }

        // Microsoft: the query (or the path) says which document.
        let named = ["docid", "resid", "sourcedoc", "wopisrc", "id"].compactMap { query($0) }.first?
            .trimmingCharacters(in: CharacterSet(charactersIn: "{}")).lowercased()
        let page = path.last?.lowercased() ?? ""
        let viewing = ["view", "embedview", "interactivepreview"].contains(query("action")?.lowercased() ?? "")
        let ending = (query("file") as NSString?)?.pathExtension.lowercased() ?? ""
        let app = query("app")?.lowercased() ?? ""
        /// Word, Excel or PowerPoint, as far as the address says.
        func office(_ hint: String) -> String {
            if hint == "w" || ["doc", "docx"].contains(ending) || app == "word" { return "Word" }
            if hint == "x" || ["xls", "xlsx", "xlsm", "csv"].contains(ending) || app == "excel" { return "Excel" }
            if hint == "p" || ["ppt", "pptx"].contains(ending) || app == "powerpoint" { return "PowerPoint" }
            return "Microsoft 365"
        }

        let cloud = ["word.cloud.microsoft": ("Word", "w"), "excel.cloud.microsoft": ("Excel", "x"), "powerpoint.cloud.microsoft": ("PowerPoint", "p")]
        if let (service, _) = cloud[host] {
            if let named { return found(service, named, keep: nil) }
            guard path.count >= 2, path[0] == "open" else { return nil }
            return found(service, path.joined(separator: "/"), keep: nil)
        }
        if host.hasSuffix(".officeapps.live.com") {
            guard page.hasSuffix("editorframe.aspx") || page == "xlviewerinternal.aspx" || page == "powerpointframe.aspx",
                  !viewing, let named else { return nil }
            let hint = host.hasPrefix("word") || path.first == "we" ? "w"
                : host.hasPrefix("excel") || path.first == "x" ? "x"
                : host.hasPrefix("powerpoint") || path.first == "p" ? "p" : ""
            return found(office(hint), named, keep: nil)
        }
        if host == "onedrive.live.com" {
            guard ["edit.aspx", "edit", "doc.aspx", "doc2.aspx"].contains(page), !viewing, let named else { return nil }
            return found(office(""), named, keep: nil)
        }
        if host.hasSuffix(".sharepoint.com") {
            guard !viewing else { return nil }
            if ["doc.aspx", "doc2.aspx", "wopiframe.aspx"].contains(page), let named {
                let service = office("")
                return service == "Microsoft 365" && query("action")?.lowercased() != "edit" ? nil : found(service, named, keep: nil)
            }
            // A document's own link: /:w:/…, /:x:/…, /:p:/….
            if path.count >= 2, [":w:", ":x:", ":p:"].contains(path[0]) {
                return found(office(String(path[0].dropFirst().dropLast())), host + "/" + path.joined(separator: "/"), keep: nil)
            }
        }
        return nil
    }

    /// The 32 hex digits naming a Notion page: a page opened over another (`p`), else the last part of the path.
    private static func notion(_ path: [String], _ over: String?) -> String? {
        let last = (over ?? path.last ?? "").replacingOccurrences(of: "-", with: "").lowercased()
        let id = String(last.suffix(32))
        return id.count == 32 && id.allSatisfy(\.isHexDigit) ? id : nil
    }

    /// The tab's title without the editor's own ending, 80 characters at most.
    static func title(_ tabTitle: String, service: String) -> String {
        var title = tabTitle.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let endings = ["word", "excel", "powerpoint", "microsoft word online", "microsoft excel online", "microsoft powerpoint online",
                       "word for the web", "excel for the web", "powerpoint for the web", "microsoft 365", "notion", "pages", "numbers",
                       "keynote", "dropbox paper", "dropbox", "apple icloud", "icloud"]
        while let cut = [" - ", " \u{2013} ", " \u{2014} ", " | "].compactMap({ title.range(of: $0, options: .backwards) })
            .max(by: { $0.lowerBound < $1.lowerBound }) {
            let end = title[cut.upperBound...].lowercased()
            // "Google Docs" in any language starts with the company's name.
            guard endings.contains(end) || end.hasPrefix("google ") || end.hasPrefix("zoho ") else { break }
            title = String(title[..<cut.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return title.isEmpty ? service : String(title.prefix(80))
    }

    #if DEBUG
    /// Made-up addresses, checked once per run.
    static let selfCheck: Void = {
        func service(_ address: String) -> String? { URL(string: address).flatMap(document)?.service }
        func same(_ a: String, _ b: String) -> Bool {
            URL(string: a).flatMap(document)?.identity == URL(string: b).flatMap(document)?.identity && service(a) != nil
        }
        assert(service("https://docs.google.com/document/d/1AbC/edit") == "Google Docs")
        assert(service("https://docs.google.com/spreadsheets/u/1/d/1AbC/edit#gid=0") == "Google Sheets")
        assert(service("https://docs.google.com/presentation/d/1AbC") == "Google Slides")
        assert(same("https://docs.google.com/document/d/1AbC/edit?tab=t.0", "https://docs.google.com/document/d/1AbC#x"))
        assert(URL(string: "https://me:pw@docs.google.com/document/d/1AbC/edit?usp=sharing#h")
            .flatMap(document)?.address.absoluteString == "https://docs.google.com/document/d/1AbC/edit")
        assert(service("https://word.cloud.microsoft/open/onedrive/?docId=A1&driveId=B2") == "Word")
        assert(service("https://contoso.sharepoint.com/:x:/r/sites/a/Shared%20Documents/b.xlsx?d=w1") == "Excel")
        assert(service("https://contoso.sharepoint.com/sites/a/_layouts/15/Doc.aspx?sourcedoc=%7B1-2%7D&file=a.pptx&action=edit") == "PowerPoint")
        assert(service("https://onedrive.live.com/edit.aspx?resid=AB!12&app=Excel") == "Excel")
        assert(service("https://word-edit.officeapps.live.com/we/wordeditorframe.aspx?WOPISrc=abc") == "Word")
        assert(service("https://www.notion.so/team/My-page-0123456789abcdef0123456789abcdef") == "Notion")
        assert(service("https://www.icloud.com/numbers/0ab1cd#Budget") == "Numbers")
        assert(service("https://paper.dropbox.com/doc/Plan--AbC123") == "Dropbox Paper")
        assert(service("https://sheet.zoho.eu/sheet/open/abc") == "Zoho Sheet")
        for refused in [
            "https://docs.google.com.evil.com/document/d/1AbC/edit", "https://evil.com/docs.google.com/document/d/1AbC",
            "https://xdocs.google.com/document/d/1AbC", "https://docs.google.com/document/u/0/", "https://docs.google.com/forms/d/1AbC/edit",
            "https://docs.google.com/document/d/e/2PACX/pub", "file:///document/d/1AbC", "https://word.cloud.microsoft/",
            "https://evilsharepoint.com/:w:/r/a.docx", "https://contoso.sharepoint.com/sites/a/SitePages/Home.aspx",
            "https://contoso.sharepoint.com/_layouts/15/Doc.aspx?sourcedoc=1&file=a.docx&action=view",
            "https://www.notion.so/pricing", "https://notion.so.evil.com/0123456789abcdef0123456789abcdef", "https://www.icloud.com/mail",
        ] { assert(service(refused) == nil, refused) }
        assert(title("Q3 plan - Google Docs", service: "Google Docs") == "Q3 plan")
        assert(title("Budget \u{2013} 2027 - Excel", service: "Excel") == "Budget \u{2013} 2027")
        assert(title("", service: "Google Docs") == "Google Docs")
    }()
    #endif
}
