import AppKit
import SwiftUI
import YabStore

/// The host supplies Albor's saved-chat payload. The panel view remains the original ChatColumn.
@MainActor
public final class AlborOriginalPanelMount {
    private let browser: Browser
    private let feed = ChatFeed()

    public init() {
        browser = Browser(windowID: UUID())
    }

    /// Smoke-test entry point. Copy only a made-up chat into Yab's isolated test world.
    public func makePreview(savedConversation data: Data, width: CGFloat = 380) throws -> NSView {
        guard Store.testing, Store.world == "albor-panel-probe" else { throw PreviewError.testProfileRequired }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let saved = try decoder.decode(SavedConversation.self, from: data)
        let items: [ChatItem] = saved.messages.map { message in
            ChatItem(id: UUID().uuidString, kind: message.role == "user" ? .asked : .message,
                     text: message.content, state: .done, began: message.timestamp)
        }
        let chat = Chat(id: saved.id, title: saved.title, began: .field, cli: saved.plan ?? "mac",
                        items: items, state: "done", answer: items.last(where: { $0.kind == .message })?.text ?? "",
                        started: saved.created, updated: saved.updated)
        Chats.shared.keep(chat)
        browser.chatPinned = chat.id
        browser.chatOpen = true
        feed.follow(chat.id)
        return NSHostingView(rootView:
            ChatColumn(browser: browser, corner: Radius.surface, width: width, feed: feed)
                .allowsHitTesting(false)
                .environment(\.colorScheme, .dark)
        )
    }

    private enum PreviewError: Error { case testProfileRequired }

    private struct SavedConversation: Decodable {
        let id: String
        let title: String
        let plan: String?
        let created: Date
        let updated: Date
        let messages: [Message]

        struct Message: Decodable {
            let role: String
            let content: String
            let timestamp: Date
        }
    }
}
