// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPopularSites.swift
//  Albor
//
//  The omnibox's last resort for inline completion: well-known sites, so "you" completes to
//  youtube.com on a fresh install or in a space with no history yet. History and what the person
//  typed before always win (see SearchManager.searchSuggestions).
//

import Foundation

public enum AlborPopularSites {
    /// Most visited first: the first host that starts with what was typed wins.
    /// ponytail: one global list. Add per-region lists if users ask for local sites.
    public static let hosts: [String] = [
        "google.com", "youtube.com", "facebook.com", "instagram.com", "wikipedia.org", "x.com",
        "twitter.com", "reddit.com", "whatsapp.com", "web.whatsapp.com", "amazon.com", "chatgpt.com",
        "claude.ai", "linkedin.com", "netflix.com", "tiktok.com", "yahoo.com", "bing.com",
        "duckduckgo.com", "live.com", "outlook.com", "office.com", "microsoft.com", "apple.com",
        "icloud.com", "github.com", "gmail.com", "mail.google.com", "drive.google.com",
        "docs.google.com", "calendar.google.com", "maps.google.com", "translate.google.com",
        "gemini.google.com", "news.google.com", "pinterest.com", "twitch.tv", "discord.com",
        "spotify.com", "open.spotify.com", "ebay.com", "paypal.com", "zoom.us", "notion.so",
        "figma.com", "canva.com", "dropbox.com", "slack.com", "stackoverflow.com", "medium.com",
        "quora.com", "imdb.com", "booking.com", "airbnb.com", "tripadvisor.com", "nytimes.com",
        "bbc.com", "bbc.co.uk", "cnn.com", "theguardian.com", "weather.com", "espn.com",
        "aliexpress.com", "temu.com", "shein.com", "etsy.com", "walmart.com", "target.com",
        "bestbuy.com", "ikea.com", "zalando.com", "vinted.com", "primevideo.com", "disneyplus.com",
        "hulu.com", "max.com", "music.apple.com", "soundcloud.com", "vimeo.com", "telegram.org",
        "web.telegram.org", "messenger.com", "threads.net", "bsky.app", "snapchat.com", "tumblr.com",
        "perplexity.ai", "deepl.com", "duolingo.com", "coursera.org", "khanacademy.org",
        "udemy.com", "chess.com", "roblox.com", "steampowered.com", "store.steampowered.com",
        "epicgames.com", "playstation.com", "xbox.com", "nintendo.com", "adobe.com", "wordpress.com",
        "shopify.com", "squarespace.com", "wix.com", "trello.com", "asana.com", "atlassian.com",
        "gitlab.com", "vercel.com", "npmjs.com", "developer.apple.com", "huggingface.co",
        "openai.com", "anthropic.com", "proton.me", "mail.proton.me", "yandex.com", "baidu.com",
        "ecosia.org", "search.brave.com", "archive.org", "fandom.com", "genius.com", "goodreads.com",
        "kayak.com", "skyscanner.net", "ryanair.com", "uber.com", "deliveroo.com", "glovo.com",
        "revolut.com", "wise.com", "coinbase.com", "binance.com", "investing.com", "bloomberg.com",
        "reuters.com", "forbes.com", "wsj.com", "ft.com", "economist.com", "indeed.com",
        "glassdoor.com", "craigslist.org", "zillow.com", "speedtest.net", "wetransfer.com",
    ]

    /// The first popular host starting with `prefix`, under the same rules as history autofill.
    public static func bestHost(prefix: String) -> String? {
        guard AutofillRanking.isUsable(prefix: prefix) else { return nil }
        let needle = prefix.lowercased()
        return hosts.first { $0.hasPrefix(needle) }
    }
}
