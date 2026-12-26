// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserTools.swift
//  Nook
//
//  Tool definitions for AI-browser interaction
//

import Foundation

enum BrowserTools {
    static let navigateToURL = AIToolDefinition(
        name: "navigateToURL",
        description: "Navigate the current tab to a URL, or open a new tab with the URL",
        parameters: [
            "type": "object",
            "properties": [
                "url": ["type": "string", "description": "The URL to navigate to"],
                "newTab": ["type": "boolean", "description": "Whether to open in a new tab (default: false)"]
            ],
            "required": ["url"]
        ]
    )

    static let readPageContent = AIToolDefinition(
        name: "readPageContent",
        description: "Read the text content of the current page, including title, URL, and body text",
        parameters: [
            "type": "object",
            "properties": [
                "maxLength": ["type": "integer", "description": "Maximum character length to return (default: 8000)"],
                "selector": ["type": "string", "description": "Optional CSS selector to read content from a specific element"]
            ]
        ]
    )

    static let clickElement = AIToolDefinition(
        name: "clickElement",
        description: "Click an element on the page. Provide EITHER a CSS selector OR the visible text of the element to click. When using text, it finds buttons, links, and inputs whose visible text contains your query.",
        parameters: [
            "type": "object",
            "properties": [
                "selector": ["type": "string", "description": "CSS selector for the element to click"],
                "text": ["type": "string", "description": "Visible text of the element to click (searches buttons, links, inputs, [role=button])"]
            ]
        ]
    )

    static let fillField = AIToolDefinition(
        name: "fillField",
        description: "Type text into a field on the page, found by its label, placeholder or name",
        parameters: [
            "type": "object",
            "properties": [
                "label": ["type": "string", "description": "The field's label, placeholder or name"],
                "text": ["type": "string", "description": "The text to type into the field"]
            ],
            "required": ["label", "text"]
        ]
    )

    static let getInteractiveElements = AIToolDefinition(
        name: "getInteractiveElements",
        description: "Get all interactive elements on the page (buttons, links, inputs, selects) with their text, type, selector, and attributes. Essential before clicking — use this to see what you can interact with.",
        parameters: [
            "type": "object",
            "properties": [
                "filter": ["type": "string", "description": "Optional text filter to narrow results (case-insensitive match on text/aria-label/placeholder)"],
                "limit": ["type": "integer", "description": "Maximum number of elements to return (default: 50)"]
            ]
        ]
    )

    static let extractStructuredData = AIToolDefinition(
        name: "extractStructuredData",
        description: "Extract structured data from the page (schema.org, Open Graph, meta tags, or custom selectors)",
        parameters: [
            "type": "object",
            "properties": [
                "type": [
                    "type": "string",
                    "enum": ["schema_org", "open_graph", "meta", "custom"],
                    "description": "Type of data to extract"
                ],
                "selectors": [
                    "type": "array",
                    "items": ["type": "string"],
                    "description": "CSS selectors for custom extraction"
                ]
            ],
            "required": ["type"]
        ]
    )

    static let summarizePage = AIToolDefinition(
        name: "summarizePage",
        description: "Get the full text content of the page for summarization",
        parameters: [
            "type": "object",
            "properties": [:] as [String: Any]
        ]
    )

    static let searchInPage = AIToolDefinition(
        name: "searchInPage",
        description: "Search for text on the current page and return matches with surrounding context",
        parameters: [
            "type": "object",
            "properties": [
                "query": ["type": "string", "description": "Text to search for on the page"]
            ],
            "required": ["query"]
        ]
    )

    static let getTabList = AIToolDefinition(
        name: "getTabList",
        description: "Get the tabs of the current space in sidebar order: index, title, URL, section (favorites, pinned or tabs) and folder. Call it before reorganizeTabs.",
        parameters: [
            "type": "object",
            "properties": [:] as [String: Any]
        ]
    )

    static let switchTab = AIToolDefinition(
        name: "switchTab",
        description: "Switch to a tab by its index (0-based) from the tab list",
        parameters: [
            "type": "object",
            "properties": [
                "index": ["type": "integer", "description": "Index of the tab to switch to"]
            ],
            "required": ["index"]
        ]
    )

    static let createTab = AIToolDefinition(
        name: "createTab",
        description: "Create a new tab, optionally with a URL",
        parameters: [
            "type": "object",
            "properties": [
                "url": ["type": "string", "description": "Optional URL to load in the new tab"]
            ]
        ]
    )

    // Albor: reorganising the current space's tabs. The person sees the whole plan and confirms
    // it once; one Undo reverts it.
    static let reorganizeTabs = AIToolDefinition(
        name: "reorganizeTabs",
        description: """
            Reorganize the current space's tabs in one step, for requests like "organise my tabs by school subject" or \
            "put my YouTube tabs in a Music folder". Call getTabList first and refer to tabs by its index. Favorites can't be changed. \
            The person sees the whole plan and confirms it once; one Undo reverts it. Folders are listed top to bottom in the order given, \
            with their tabs in the order given. Tabs you don't mention stay where they are.
            """,
        parameters: [
            "type": "object",
            "properties": [
                "folders": [
                    "type": "array",
                    "description": "Folders to fill. An existing folder with the same name in that section is reused.",
                    "items": [
                        "type": "object",
                        "properties": [
                            "name": ["type": "string", "description": "Folder name, short, Title Case"],
                            "tabs": ["type": "array", "items": ["type": "integer"], "description": "Tab indexes from getTabList"],
                            "section": ["type": "string", "enum": ["tabs", "pinned"], "description": "Where the folder goes; default tabs"],
                        ],
                        "required": ["name", "tabs"],
                    ],
                ],
                "rename": [
                    "type": "array",
                    "description": "Shorter titles for tabs",
                    "items": [
                        "type": "object",
                        "properties": [
                            "tab": ["type": "integer"],
                            "title": ["type": "string"],
                        ],
                        "required": ["tab", "title"],
                    ],
                ],
                "pin": ["type": "array", "items": ["type": "integer"], "description": "Tabs to move to the pinned section, outside folders"],
                "unpin": ["type": "array", "items": ["type": "integer"], "description": "Pinned tabs to move to the tabs section, outside folders"],
                "close": ["type": "array", "items": ["type": "integer"], "description": "Tabs to close, such as duplicates. Only when the person asked for it."],
            ],
        ] as [String: Any]
    )

    /// Albor: the built-in Organize Tabs (folders, duplicates, short titles) on Apple's model.
    static let organizeTabs = AIToolDefinition(
        name: "organizeTabs",
        description: "Tidy the current space's loose tabs into folders automatically, close duplicates and shorten titles. Pass how the person wants them grouped, if they said. The person confirms the plan once.",
        parameters: [
            "type": "object",
            "properties": [
                "groupBy": ["type": "string", "description": "How to group, in the person's words, e.g. \"by school subject\". Empty for the usual topics."]
            ]
        ]
    )

    static let getSelectedText = AIToolDefinition(
        name: "getSelectedText",
        description: "Get the currently selected text on the page",
        parameters: [
            "type": "object",
            "properties": [:] as [String: Any]
        ]
    )

    static let executeJavaScript = AIToolDefinition(
        name: "executeJavaScript",
        description: "Execute arbitrary JavaScript on the current page. Use with caution.",
        parameters: [
            "type": "object",
            "properties": [
                "code": ["type": "string", "description": "JavaScript code to execute"]
            ],
            "required": ["code"]
        ]
    )

    // Albor AI as the browser assistant (step 5, 20 Dec 2026). Each shows its results to the person
    // as cards under the reply: live settings, tabs to switch to.
    static let findSettings = AIToolDefinition(
        name: "findSettings",
        description: "Find an Albor setting the person asks about (how to change, turn on or off something in Albor). The matching settings appear under your reply as live controls the person can change there.",
        parameters: [
            "type": "object",
            "properties": [
                "query": ["type": "string", "description": "What the setting is about, in a few words"]
            ],
            "required": ["query"]
        ]
    )

    static let findTabs = AIToolDefinition(
        name: "findTabs",
        description: "Find a tab by what it's about, in every space and in recent history. The matches appear under your reply as buttons the person clicks to go there.",
        parameters: [
            "type": "object",
            "properties": [
                "query": ["type": "string", "description": "Words from the tab's title or site"]
            ],
            "required": ["query"]
        ]
    )

    static let findEmails = AIToolDefinition(
        name: "findEmails",
        description: "Search the person's webmail for emails and read the list of results.",
        parameters: [
            "type": "object",
            "properties": [
                "query": ["type": "string", "description": "What to search the mailbox for: sender, subject or words"]
            ],
            "required": ["query"]
        ]
    )

    /// Albor: typing in documents (AlborWrite). Not in `allTools`: only a model with a key gets it
    /// (`BrowserToolExecutor.availableToolDefinitions`), never Albor AI on this Mac.
    static let write = AIToolDefinition(
        name: AlborWrite.name,
        description: AlborWrite.words,
        parameters: ["type": "object", "properties": AlborWrite.properties]
    )

    static let allTools: [AIToolDefinition] = [
        navigateToURL, readPageContent, clickElement, fillField,
        getInteractiveElements,
        extractStructuredData, summarizePage, searchInPage,
        getTabList, switchTab, createTab, reorganizeTabs, organizeTabs, getSelectedText,
        executeJavaScript, findSettings, findTabs, findEmails
    ]

    static let toolsByName: [String: AIToolDefinition] = {
        // Albor: AlborHands' tools are for models with a key, like `write`; here for their words in Settings.
        Dictionary((AlborHands.definitions + allTools + [write]).map { ($0.name, $0) }, uniquingKeysWith: { _, latest in latest })
    }()
}
