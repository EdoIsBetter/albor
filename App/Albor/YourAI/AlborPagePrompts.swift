// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPagePrompts.swift
//  Albor
//
//  The three prompts a new chat offers, by the kind of page in front, told from its address and title
//  alone: nothing is read from the page or sent anywhere. Foundation only, so it can be checked on its
//  own (scripts/albor/check-prompts).
//

import Foundation

enum AlborPagePrompts {
    enum Kind: CaseIterable {
        case other, emptyDocument, emptySheet, emptySlides, document, sheet, slides, video, product, stay, recipe, article
        case repository, codeFile, discussion, docs, openEmail, inbox, search, map, pdf
    }

    private static let usual = ["Summarize this page", "What are the main points?", "Explain it simply"]

    /// `plan`: Claude, ChatGPT or Gemini, which can type; else Albor AI on this Mac, which only answers.
    static func words(_ kind: Kind, plan: Bool) -> [String] {
        func by(_ typing: [String], _ reading: [String]) -> [String] { plan ? typing : reading }
        switch kind {
        case .other: return usual
        case .emptyDocument: return by(["Draft an outline", "Write a first paragraph", "Suggest a title"],
                                       ["Suggest an outline", "Give me opening ideas", "Suggest a title"])
        case .emptySheet: return by(["Set up a simple table", "Suggest columns to use", "Suggest a title"],
                                    ["Suggest columns to use", "Give me layout ideas", "Suggest a title"])
        case .emptySlides: return by(["Outline a presentation", "Write the first slide", "Suggest a title"],
                                     ["Outline a presentation", "Give me opening ideas", "Suggest a title"])
        case .document: return by(["Summarize this document", "Fix grammar and spelling", "Make it clearer"],
                                  ["Summarize this document", "What are the main points?", "Explain it simply"])
        case .sheet: return ["Explain these numbers", "Find mistakes", "Suggest a chart"]
        case .slides: return by(["Summarize the slides", "Suggest what's missing", "Write speaker notes"],
                                ["Summarize the slides", "Suggest what's missing", "Explain it simply"])
        // No transcript is read: only what the page itself says.
        case .video: return ["What is this video about?", "Summarize the description", "Explain the topic simply"]
        case .product: return by(["Is this a good deal?", "Pros and cons", "Compare with similar ones"],
                                 ["Is this a good deal?", "Pros and cons", "What are the key specs?"])
        case .stay: return ["Is this a good choice?", "Pros and cons", "What do reviews say?"]
        case .recipe: return ["List the ingredients", "Summarize the steps", "Make a shopping list"]
        case .article: return ["Summarize this article", "What are the key facts?", "Explain it simply"]
        case .repository: return ["What does this project do?", "How do I get started?", "Explain it simply"]
        case .codeFile: return ["Explain this code", "Find possible bugs", "Summarize this file"]
        case .discussion: return ["Summarize this discussion", "What is left to do?", "Explain it simply"]
        case .docs: return ["Summarize these docs", "How do I get started?", "Show a simple example"]
        case .openEmail: return by(["Summarize this email", "What do they need from me?", "Draft a reply"],
                                   ["Summarize this email", "What do they need from me?", "Explain it simply"])
        case .inbox: return ["What needs my attention?", "Summarize unread emails", "Find anything urgent"]
        case .search: return ["Summarize these results", "Which result is best?", "What should I search next?"]
        case .map: return ["Tell me about this place", "What do reviews say?", "What is worth seeing nearby?"]
        // Albor AI gets no words from a PDF.
        case .pdf: return by(["Summarize this PDF", "What are the main points?", "Explain it simply"], usual)
        }
    }

    /// Every prompt there is.
    static let all: Set<String> = Set(Kind.allCases.flatMap { words($0, plan: true) + words($0, plan: false) })

    static func words(address: String, title: String, plan: Bool) -> [String] {
        words(kind(address: address, title: title), plan: plan)
    }

    /// The names Google, Notion and others give a document nobody has named.
    private static let untitled = [
        "untitled document", "untitled spreadsheet", "untitled presentation", "untitled",
        "documento senza titolo", "foglio di lavoro senza titolo", "presentazione senza titolo",
        "documento sin título", "hoja de cálculo sin título", "presentación sin título",
        "document sans titre", "feuille de calcul sans titre", "présentation sans titre",
        "unbenanntes dokument", "unbenannte tabelle", "unbenannte präsentation",
        "documento sem título", "planilha sem título", "apresentação sem título",
    ]

    private static func isUntitled(_ title: String) -> Bool {
        let title = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return untitled.contains { name in
            guard title.hasPrefix(name) else { return false }
            let rest = title.dropFirst(name.count)
            return rest.isEmpty || rest.hasPrefix(" - ") || rest.hasPrefix(" \u{2013} ")
        }
    }

    static func kind(address: String, title: String) -> Kind {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host?.lowercased() else { return .other }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let path = url.pathComponents.filter { $0 != "/" }.map { $0.lowercased() }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func asked(_ name: String) -> Bool { query.contains { $0.name == name && $0.value?.isEmpty == false } }
        func on(_ sites: [String]) -> Bool { sites.contains { host == $0 || host.hasSuffix("." + $0) } }
        /// One of `words` in the path, with something after it.
        func under(_ words: Set<String>) -> Bool { path.dropLast().contains { words.contains($0) } }

        if let document = AlborEditors.document(url) {
            let empty = isUntitled(title)
            switch document.service {
            case "Google Sheets", "Excel", "Numbers", "Zoho Sheet": return empty ? .emptySheet : .sheet
            case "Google Slides", "PowerPoint", "Keynote": return empty ? .emptySlides : .slides
            default: return empty ? .emptyDocument : .document
            }
        }

        // Mail: one email open, else the list.
        if on(["mail.google.com"]) {
            let parts = (url.fragment ?? "").split(separator: "?")[...].first.map { $0.split(separator: "/") } ?? []
            if parts.first == "settings" { return .other }
            let least = ["label", "search", "category", "advanced-search"].contains(parts.first.map(String.init) ?? "") ? 3 : 2
            let id = parts.last ?? ""
            return parts.count >= least && id.count >= 16 && id.allSatisfy { $0.isLetter || $0.isNumber } ? .openEmail : .inbox
        }
        if ["outlook.live.com", "outlook.office.com", "outlook.office365.com", "outlook.cloud.microsoft"].contains(host) {
            if path.first == "calendar" || path.first == "people" { return .other }
            return under(["id"]) ? .openEmail : .inbox
        }
        if on(["mail.yahoo.com"]) { return under(["messages"]) ? .openEmail : .inbox }
        if on(["mail.proton.me"]) { return (path.last?.count ?? 0) >= 40 ? .openEmail : .inbox }

        let names = host.split(separator: ".")
        let google = names.first == "google" && (2...3).contains(names.count) && names.dropFirst().allSatisfy { $0.count <= 3 }
        if (google && path == ["search"]) || (on(["bing.com", "search.brave.com", "ecosia.org", "kagi.com", "startpage.com", "search.yahoo.com"])
            && path.last == "search") || (host == "duckduckgo.com" && path.isEmpty) {
            return asked("q") || asked("p") || asked("query") ? .search : .other
        }
        if (google && path.first == "maps") || host.hasPrefix("maps.google.") || on(["maps.apple.com", "openstreetmap.org"]) { return .map }

        if (on(["youtube.com"]) && ((path == ["watch"] && asked("v")) || (path.count == 2 && ["shorts", "live"].contains(path[0]))))
            || (host == "youtu.be" && path.count == 1)
            || (on(["vimeo.com"]) && path.last.map { $0.count > 5 && $0.allSatisfy(\.isNumber) } == true) { return .video }

        if url.pathExtension.lowercased() == "pdf" || (on(["arxiv.org"]) && path.first == "pdf") { return .pdf }

        if ["github.com", "gitlab.com", "bitbucket.org", "codeberg.org"].contains(host) {
            let own: Set<String> = ["settings", "orgs", "organizations", "marketplace", "explore", "notifications", "topics", "trending",
                                    "collections", "sponsors", "features", "login", "signup", "search", "apps", "users", "dashboard", "account"]
            guard path.count >= 2, !own.contains(path[0]) else { return .other }
            let rest = path.dropFirst(2).filter { $0 != "-" }
            guard let part = rest.first else { return .repository }
            if ["pull", "pulls", "issues", "discussions", "merge_requests", "pull-requests"].contains(part) {
                return rest.count > 1 ? .discussion : .other
            }
            if ["blob", "src"].contains(part) { return .codeFile }
            return ["tree", "wiki"].contains(part) ? .repository : .other
        }

        if host.hasPrefix("docs.") && host != "docs.google.com" || host.hasPrefix("developer.") || host.hasPrefix("developers.")
            || on(["readthedocs.io"]) || path.first == "docs" && host != "docs.google.com" { return .docs }

        if under(["recipe", "recipes", "ricetta", "ricette", "recette", "recettes", "rezept", "rezepte", "receta", "recetas"])
            || (on(["allrecipes.com", "giallozafferano.it", "giallozafferano.com"]) && path.last?.hasSuffix(".html") == true) { return .recipe }

        if (on(["booking.com"]) && path.first == "hotel") || (names.first == "airbnb" && path.first == "rooms")
            || (names.first == "tripadvisor" && path.last?.contains("_review") == true) { return .stay }

        let shop = names.first.map(String.init) ?? ""
        if (shop == "amazon" && (under(["dp"]) || under(["product"]))) || (shop == "ebay" && under(["itm"]))
            || (shop == "etsy" && under(["listing"])) || (shop == "aliexpress" && under(["item"]))
            || (shop == "walmart" && under(["ip"])) || (["target", "ikea"].contains(shop) && under(["p"]))
            || under(["product", "products"]) { return .product }

        let news = ["nytimes.com", "bbc.com", "bbc.co.uk", "theguardian.com", "reuters.com", "apnews.com", "cnn.com", "washingtonpost.com",
                    "theverge.com", "arstechnica.com", "repubblica.it", "corriere.it", "ansa.it", "ilpost.it", "lemonde.fr", "elpais.com"]
        let slug = path.last?.filter { $0 == "-" }.count ?? 0
        let dated = zip(path, path.dropFirst()).contains { year, month in
            year.count == 4 && year.hasPrefix("20") && year.allSatisfy(\.isNumber) && month.count <= 3
        }
        if (on(["wikipedia.org"]) && path.count == 2 && path[0] == "wiki" && path[1] != "main_page" && !path[1].contains(":"))
            || (on(["medium.com"]) && slug >= 3) || (on(["substack.com"]) && under(["p"]))
            || (on(news) && (slug >= 3 || dated || under(["article", "articles"])))
            || ((under(["article", "articles", "blog", "news", "story"]) || dated) && slug >= 2) { return .article }
        return .other
    }
}
