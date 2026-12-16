// Licensed under GPL-3.0. See LICENSE.
//
//  CommandPaletteView.swift
//  Nook
//
//  Created by Maciek Bagiński on 28/07/2025.
//

import AppKit
import SwiftUI
import Garnish
import NookDesign
import NookSettings
import NookWeb
import NookUI

/// What a key does with the typed text, at the trailing edge of the field or a row: a label and a keycap.
private struct PaletteKeyHint: View {
    let label: String
    let key: String

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(NookDesign.Font.body)
                .foregroundStyle(Color.secondary)

            Text(key)
                .font(NookDesign.Font.caption)
                .foregroundStyle(Color.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    NookDesign.Radius.shape(NookDesign.Radius.xs)
                        .fill(NookDesign.Surface.fill)
                )
                .overlay(
                    NookDesign.Radius.shape(NookDesign.Radius.xs)
                        .stroke(NookDesign.Surface.hairline, lineWidth: 0.5)
                )
        }
        .allowsHitTesting(false)
        .transition(
            .blur(intensity: 4, scale: 0.92)
            .animation(NookDesign.Motion.standard)
        )
    }
}

struct CommandPaletteView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(AIService.self) private var aiService
    @Environment(CommandPalette.self) private var commandPalette
    @EnvironmentObject var gradientColorManager: GradientColorManager
    @State private var searchManager = SearchManager()
    @Environment(\.nookSettings) var nookSettings

    @FocusState private var isSearchFocused: Bool
    @State private var text: String = ""
    @State private var selectedSuggestionIndex: Int = -1
    @State private var hoveredSuggestionIndex: Int? = nil
    @State private var userTypedText: String = ""
    @State private var isNavigatingSuggestion: Bool = false
    @State private var activeSiteSearch: SiteSearchEntry? = nil
    /// Set by a deletion, so backspacing out of a completion does not bring it straight back.
    @State private var completionSuppressed: Bool = false
    /// Shift held a beat, which moves the highlight to the Look It Up row.
    @State private var shiftHeld: Bool = false
    @State private var shiftHold: Task<Void, Never>?
    /// Read when the palette opens: the answer can reach the Keychain, and rows ask it on every render.
    @State private var lookupAvailable = false

    private var siteSearchMatch: SiteSearchEntry? {
        guard activeSiteSearch == nil else { return nil }
        return SiteSearchEntry.match(for: text, in: nookSettings.siteSearchEntries)
    }

    /// True while an input method is composing, i.e. the field editor holds marked text.
    ///
    /// SwiftUI delivers `onKeyPress` ahead of the text input context, so without this the
    /// palette eats the keys a CJK input method needs: Return commits a candidate rather
    /// than submitting, and the arrow keys pick candidates rather than moving through
    /// suggestions. Handlers return `.ignored` while this is true so the IME gets them.
    private var isComposing: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
    }

    /// A leading tab, then the row for what was typed, then the rest. Index -1 is the top row,
    /// which Return takes.
    private var visibleSuggestions: [SearchManager.SearchSuggestion] {
        var found = searchManager.suggestions
        // Albor: Google's own calculator row ("= 3.1 miles") repeats the answer shown on top.
        if quickAnswer != nil {
            found = found.filter { row in
                if case .search = row.type { return !row.text.hasPrefix("= ") }
                return true
            }
        }
        if activeSiteSearch != nil {
            found = found.filter {
                if case .search = $0.type { return true }
                return false
            }
        }
        guard let primary = primarySuggestion else { return found }
        let rest = found.filter { row in
            switch row.type {
            case .tab, .history: return true
            case .url, .search: return row.text.caseInsensitiveCompare(primary.text) != .orderedSame
            }
        }
        // The Look It Up row stands under the typed row as the typed search again; `lookupRowIndex` marks it.
        // Albor Smart Search: under a Top Hit or a quick site search, the plain search for what
        // was typed stays as the next row, as in Safari.
        let plain = userTypedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let plainRow: [SearchManager.SearchSuggestion] = primary.label == nil ? [] :
            [SearchManager.SearchSuggestion(text: plain, type: isLikelyURL(plain) ? .url : .search)]
        let others = rest.filter { $0.id != leadTab?.id && !(primary.label != nil && $0.label == nil && $0.text.caseInsensitiveCompare(plain) == .orderedSame) }
        let typed = (lookupRowIndex == nil ? [primary] : [primary, primary]) + plainRow
        return Array(((leadTab.map { [$0] } ?? []) + typed + others).prefix(5))
    }

    /// The open tab that heads the list, so Return switches to it: the first whose host or title
    /// starts with what was typed. None from the URL bar, where Return edits the current tab.
    private var leadTab: SearchManager.SearchSuggestion? {
        guard activeSiteSearch == nil, !commandPalette.shouldNavigateCurrentTab else { return nil }
        return searchManager.suggestions.first {
            guard case .tab(let match) = $0.type else { return false }
            return typedStartsTab(userTypedText, title: match.title, url: match.url)
        }
    }

    /// Albor Smart Search: the answer to a sum or a unit conversion that was typed, if it is one.
    private var quickAnswer: AlborQuickAnswer? {
        guard activeSiteSearch == nil, !commandPalette.alborAskMode else { return nil }
        return AlborQuickAnswer.answer(for: userTypedText)
    }

    /// Albor: how many rows sit above the captioned groups: a leading tab, the typed row, Look It
    /// Up, and the plain search under a Top Hit or quick site search.
    private var topRowCount: Int {
        typedRowIndex + 1 + (lookupRowIndex == nil ? 0 : 1) + (primarySuggestion?.label == nil ? 0 : 1)
    }

    /// Where the row for what was typed sits: under a leading tab, else first.
    private var typedRowIndex: Int { leadTab == nil ? 0 : 1 }

    /// What Shift-Return looks up: the highlighted search row, else the typed text when Return
    /// would search it. Nil for an address, a site search, or with Look It Up unavailable.
    private var lookupText: String? {
        guard activeSiteSearch == nil, siteSearchMatch == nil, lookupAvailable else { return nil }
        let row = selectedSuggestionIndex >= 0 && selectedSuggestionIndex < visibleSuggestions.count
            ? visibleSuggestions[selectedSuggestionIndex] : primarySuggestion
        guard let row, case .search = row.type else { return nil }
        let request = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return request.isEmpty ? nil : request
    }

    /// The Look It Up row's place, right under the typed row, when Return there would search.
    /// Judged on the typed text, not the field's, so the rows hold still while the arrows move.
    private var lookupRowIndex: Int? {
        guard activeSiteSearch == nil,
              SiteSearchEntry.match(for: userTypedText, in: nookSettings.siteSearchEntries) == nil,
              lookupAvailable,
              let primary = primarySuggestion, case .search = primary.type else { return nil }
        return typedRowIndex + 1
    }

    /// The row drawn selected. With Shift down on the top row or the typed row, that is the Look It Up row.
    private var highlightedIndex: Int {
        if shiftHeld, selectedSuggestionIndex <= typedRowIndex, let lookupRowIndex { return lookupRowIndex }
        return max(selectedSuggestionIndex, 0)
    }

    /// What Return does with what was typed: the completed host, the address, or a search.
    private var primarySuggestion: SearchManager.SearchSuggestion? {
        let typed = userTypedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return nil }
        if let host = completionHost { return SearchManager.SearchSuggestion(text: host, type: .url) }
        // Albor Smart Search: "wiki cats" searches a site you've searched on before; otherwise a
        // bookmark that starts with what was typed is the Top Hit.
        if activeSiteSearch == nil, let quick = quickSiteSearch { return quick }
        if activeSiteSearch == nil, let hit = topHit { return hit }
        return SearchManager.SearchSuggestion(text: typed, type: activeSiteSearch == nil && isLikelyURL(typed) ? .url : .search)
    }

    /// Albor: "wiki cats" → Search Wikipedia for "cats", from a site learned or set up in Settings.
    private var quickSiteSearch: SearchManager.SearchSuggestion? {
        let typed = userTypedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let space = typed.firstIndex(of: " ") else { return nil }
        let word = String(typed[..<space]).lowercased()
        let query = typed[space...].trimmingCharacters(in: .whitespaces)
        guard word.count >= 2, !query.isEmpty, !isLikelyURL(typed) else { return nil }
        if let site = AlborSiteSearchLearner.match(word), let url = site.url(for: query) {
            return SearchManager.SearchSuggestion(text: url.absoluteString, type: .url,
                                                  label: "Search \(site.name) for “\(query)”", icon: "magnifyingglass.circle.fill")
        }
        if let entry = nookSettings.siteSearchEntries.first(where: {
            $0.name.lowercased().hasPrefix(word) || $0.domain.lowercased().hasPrefix(word)
        }), let url = entry.searchURL(for: query) {
            return SearchManager.SearchSuggestion(text: url.absoluteString, type: .url,
                                                  label: "Search \(entry.name) for “\(query)”", icon: "magnifyingglass.circle.fill")
        }
        return nil
    }

    /// Albor: a bookmark whose name or site starts with what was typed (2+ letters), as Safari's Top Hit.
    private var topHit: SearchManager.SearchSuggestion? {
        let typed = userTypedText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard typed.count >= 2, leadTab == nil else { return nil }
        return searchManager.suggestions.first { row in
            guard row.isBookmark, let label = row.label?.lowercased() else { return false }
            let host = URL(string: row.text)?.host?.lowercased().replacingOccurrences(of: "www.", with: "") ?? ""
            return label.hasPrefix(typed) || label.split(separator: " ").contains { $0.hasPrefix(typed) } || host.hasPrefix(typed)
        }
    }

    private static let shiftHoldDelay: Duration = .milliseconds(180)

    let commandPaletteWidth: CGFloat = 765
    let commandPaletteHorizontalPadding: CGFloat = 10
    
    /// Active window width
    private var currentWindowWidth: CGFloat {
        // Albor: this palette's own window, not whichever window is key.
        return windowState.window?.frame.width ?? NSApplication.shared.keyWindow?.frame.width ?? 0
    }
    
    /// Check if the command palette fits in the window
    private var isWindowTooNarrow: Bool {
        let requiredWidth = commandPaletteWidth + (commandPaletteHorizontalPadding * 2)
        return currentWindowWidth <= requiredWidth
    }
    
    /// Caclulate the correct command palette width
    private var effectiveCommandPaletteWidth: CGFloat {
        // Albor: from a field, as wide as it; at least 560 (a short field, e.g. in the top tabs bar),
        // never past the window's 12 pt gaps.
        if let anchor = alborAnchor, isInline { return anchor.width }
        if let anchor = alborAnchor {
            let window = windowState.window?.contentView?.bounds.width ?? 1000
            return min(max(anchor.width + Self.alborAnchorOutset * 2, Self.alborMinWidth), window - NookDesign.Chrome.pageInset * 2)
        }
        if isWindowTooNarrow {
            return max(200, currentWindowWidth - (commandPaletteHorizontalPadding * 2))
        } else {
            return commandPaletteWidth
        }
    }

    /// Albor: the address field's frame when the palette was opened from it.
    private var alborAnchor: CGRect? {
        guard commandPalette.alborAnchored else { return nil }
        let frame = commandPalette.alborAnchorFrame ?? AlborWindowUI.of(windowState.id).addressFrame
        return frame.width > 0 ? frame : nil
    }

    /// Albor: the field itself is the panel (see `CommandPalette.alborInline`).
    private var isInline: Bool { alborAnchor != nil && commandPalette.alborInline }

    /// The panel covers the field and the bar's 4pt padding round it, so it reads as the bar growing.
    static let alborAnchorOutset: CGFloat = TopBarMetrics.horizontalPadding
    static let alborMinWidth: CGFloat = 560

    /// From the centred layout to the field: the stack is centred in the window, 328 tall.
    private var alborAnchorOffset: CGSize {
        guard let anchor = alborAnchor, let size = windowState.window?.contentView?.bounds.size else { return .zero }
        let width = effectiveCommandPaletteWidth
        if isInline {
            return CGSize(width: anchor.minX - (size.width - width) / 2, height: anchor.minY - (size.height - alborStackHeight) / 2)
        }
        // Kept inside the window when the panel is wider than the field.
        let left = min(anchor.minX - Self.alborAnchorOutset, size.width - NookDesign.Chrome.pageInset - width)
        let top = anchor.minY - TopBarMetrics.verticalPadding
        return CGSize(width: left - (size.width - width) / 2, height: top - (size.height - alborStackHeight) / 2)
    }

    /// The panel's frame: 328 centred; from the address field, everything below the field to 12
    /// above the window's bottom, so the list has room downward and never pushes the panel up.
    private var alborStackHeight: CGFloat {
        guard let anchor = alborAnchor, let size = windowState.window?.contentView?.bounds.size else { return 328 }
        if isInline { return max(AlborInlineField.height, size.height - anchor.minY - NookDesign.Chrome.pageInset) }
        return max(328, size.height - (anchor.minY - TopBarMetrics.verticalPadding) - NookDesign.Chrome.pageInset)
    }

    var body: some View {
        let isVisible = commandPalette.isVisible
        let textFieldColor: Color = text.isEmpty ? .secondary : .primary

        return ZStack {
            // Albor: a light scrim, so the window behind softens (wireframe pop-ups).
            Color.black.opacity(isInline ? 0 : 0.14)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .backgroundDraggable(onClick: {
                    commandPalette.close()
                })

            // Albor (owner, 12 Dec 2026): no gaps around the spacers. The default 8s made this layer
            // 16 pt taller than the panel, which reaches the window's bottom, so the whole window's
            // layout grew past the window and the page card lost part of its top and bottom gap.
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    VStack {
                        VStack(alignment: .center,spacing: 6) {
                            HStack(spacing: isInline ? AlborInlineField.spacing : 15) {
                                if isInline {
                                    // The field's own icon, where it was.
                                    AlborIcon(.search, size: 15).foregroundStyle(.secondary)
                                } else {
                                    Image(systemName: leadingIconName)
                                    .id(leadingIconName)
                                    .transition(.blur(intensity: 2, scale: 0.6).animation(NookDesign.Motion.standard))
                                    .font(NookDesign.Font.bodyRegular)
                                    .foregroundStyle(Color.primary)
                                    .frame(width: 15)
                                }

                                if let site = activeSiteSearch {
                                    Text(site.name)
                                        .font(NookDesign.Font.label)
                                        .foregroundStyle(Garnish.contrastingShade(of: site.color, targetRatio: 4.5, blendStyle: .strong) ?? .white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(site.color)
                                        .clipShape(Capsule())
                                        .transition(
                                            .blur(intensity: 8, scale: 0.6)
                                            .animation(NookDesign.Motion.spring)
                                        )
                                }

                                ZStack(alignment: .trailing) {
                                    TextField(
                                        AlborRamble.shared.placeholder(commandPalette.alborAskMode
                                            ? "Ask Albor anything…"
                                            : activeSiteSearch != nil
                                            ? "Search \(activeSiteSearch!.name)..."
                                            : isInline ? "Search or enter address" : "Search or enter URL..."),
                                        text: $text
                                    )
                                    .textFieldStyle(.plain)
                                    .font(isInline ? NookDesign.Font.body : NookDesign.Font.heading)
                                    .foregroundColor(textFieldColor)
                                    .tint(gradientColorManager.accentColor)
                                    .overlay(alignment: .leading) {
                                        if let suffix = inlineCompletionSuffix {
                                            (Text(text).foregroundColor(.clear) + Text(suffix).foregroundColor(.secondary))
                                                .font(isInline ? NookDesign.Font.body : NookDesign.Font.heading)
                                                .lineLimit(1)
                                                .allowsHitTesting(false)
                                        }
                                    }
                                    .focused($isSearchFocused)
                                    .onKeyPress(.tab) {
                                        if isComposing { return .ignored }
                                        if let match = siteSearchMatch, activeSiteSearch == nil {
                                            withAnimation(NookDesign.Motion.spring) {
                                                activeSiteSearch = match
                                            }
                                            text = ""
                                            return .handled
                                        }
                                        if acceptInlineCompletion() { return .handled }
                                        // With nothing selected, Tab moves to the first suggestion. It passes the
                                        // Look It Up row, so Tab twice still opens that suggestion.
                                        let firstSuggestion = lookupRowIndex == 1 ? 2 : 1
                                        if selectedSuggestionIndex < 0 && visibleSuggestions.count > firstSuggestion {
                                            navigateSuggestions(direction: 1)
                                            if selectedSuggestionIndex < firstSuggestion { navigateSuggestions(direction: 1) }
                                            return .handled
                                        }
                                        // Tab with a selected suggestion = accept it (same as Enter)
                                        if selectedSuggestionIndex >= 0 && selectedSuggestionIndex < visibleSuggestions.count {
                                            selectRow(selectedSuggestionIndex)
                                            return .handled
                                        }
                                        return .ignored
                                    }
                                    .onKeyPress(keys: [.return]) { press in
                                        if isComposing { return .ignored }
                                        // Shift-Return looks a search up. On an address it is Return.
                                        if press.modifiers.contains(.shift), let request = lookupText {
                                            startLookup(request)
                                            return .handled
                                        }
                                        handleReturn()
                                        return .handled
                                    }
                                    .onKeyPress(.rightArrow) {
                                        if isComposing || !caretIsAtEnd { return .ignored }
                                        return acceptInlineCompletion() ? .handled : .ignored
                                    }
                                    .onKeyPress(.upArrow) {
                                        if isComposing { return .ignored }
                                        navigateSuggestions(direction: -1)
                                        return .handled
                                    }
                                    .onKeyPress(.downArrow) {
                                        if isComposing { return .ignored }
                                        navigateSuggestions(direction: 1)
                                        return .handled
                                    }
                                    .onKeyPress(.escape) {
                                        if isComposing { return .ignored }
                                        if activeSiteSearch != nil {
                                            withAnimation(NookDesign.Motion.standard) {
                                                activeSiteSearch = nil
                                            }
                                            return .handled
                                        }
                                        commandPalette.close()
                                        return .handled
                                    }
                                    .onKeyPress(keys: [.delete]) { press in
                                        if isComposing { return .ignored }
                                        if press.modifiers.contains(.shift), removeSelectedHistoryRow() { return .handled }
                                        if activeSiteSearch != nil && text.isEmpty {
                                            withAnimation(NookDesign.Motion.standard) {
                                                activeSiteSearch = nil
                                            }
                                            return .handled
                                        }
                                        return .ignored
                                    }
                                    .onKeyPress(characters: CharacterSet(charactersIn: "\u{7F}")) { press in
                                        if isComposing { return .ignored }
                                        if press.modifiers.contains(.shift), removeSelectedHistoryRow() { return .handled }
                                        if activeSiteSearch != nil && text.isEmpty {
                                            withAnimation(NookDesign.Motion.standard) {
                                                activeSiteSearch = nil
                                            }
                                            return .handled
                                        }
                                        return .ignored
                                    }
                                    .onChange(of: text) { _, newValue in
                                        if isNavigatingSuggestion {
                                            isNavigatingSuggestion = false
                                            return
                                        }
                                        // Shift for a capital letter is not Shift for the second row until it stays down.
                                        holdShift(NSEvent.modifierFlags.contains(.shift))
                                        completionSuppressed = newValue.count < userTypedText.count
                                        userTypedText = newValue
                                        if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && activeSiteSearch == nil {
                                            searchManager.showOpenTabs()
                                        } else {
                                            searchManager.searchSuggestions(
                                                for: newValue
                                            )
                                        }
                                        selectedSuggestionIndex = -1
                                    }
                                    .onModifierKeysChanged(mask: .shift) { _, new in
                                        holdShift(new.contains(.shift))
                                    }

                                    if activeSiteSearch == nil, let match = siteSearchMatch {
                                        PaletteKeyHint(label: "Search \(match.name)", key: "Tab")
                                    }
                                }

                                // Owner, 16 Dec 2026: Ramble, talk instead of typing.
                                AlborMicButton(surface: commandPalette.alborAskMode ? .ask : .search) { spoken in
                                    text += (text.isEmpty || text.hasSuffix(" ") ? "" : " ") + spoken
                                }
                                .rambleSurface(commandPalette.alborAskMode ? .ask : .search)
                            }
                            .animation(NookDesign.Motion.spring, value: activeSiteSearch != nil)
                            .padding(.vertical, isInline ? 0 : 8)
                            .padding(.horizontal, isInline ? AlborInlineField.inset : 8)
                            .frame(height: isInline ? AlborInlineField.height : nil)

                            if !visibleSuggestions.isEmpty {
                                Capsule()
                                    .fill(NookDesign.Surface.hairline)
                                    .frame(height: 0.5)
                                    .frame(maxWidth: .infinity)
                            }

                            // Albor Smart Search: a sum or a unit conversion answered on top, as Safari does.
                            if let answer = quickAnswer {
                                AlborQuickAnswerCard(answer: answer) {
                                    AlborToastCenter.shared.postCopied(answer.copyText, windowID: windowState.id)
                                }
                                .padding(.horizontal, isInline ? 6 : 0)
                            }

                            if !visibleSuggestions.isEmpty {
                                CommandPaletteSuggestionsListView(
                                    suggestions: visibleSuggestions,
                                    selectedIndex: highlightedIndex,
                                    lookupIndex: lookupRowIndex,
                                    typedIndex: typedRowIndex,
                                    topRows: topRowCount,
                                    hoveredIndex: $hoveredSuggestionIndex,
                                    onSelect: { index in
                                        selectRow(index)
                                    }
                                )
                                .padding(.horizontal, isInline ? 6 : 0)
                            }

                            // Albor: Dia's footer: Ask Albor AI (a toggle) and Go.
                            AlborPaletteFooter(askMode: Bindable(commandPalette).alborAskMode, onGo: handleReturn, onNeedsAgent: {
                                commandPalette.close()
                                withAnimation(NookDesign.Motion.standard) { AlborWindowUI.of(windowState.id).askOpen = true }
                            })
                                .padding(.horizontal, isInline ? 8 : 0)
                        }
                        .padding(isInline ? EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0) : EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
                        .frame(maxWidth: .infinity)
                        .frame(width: effectiveCommandPaletteWidth)
                        .modifier(AlborPaletteSurface(inline: isInline, radius: alborAnchor != nil ? TopBarMetrics.barRadius : NookDesign.Radius.xxl))
                        .animation(
                            NookDesign.Motion.quick,
                            value: searchManager.suggestions.count
                        )
                        Spacer()
                    }
                    // Albor: top-aligned, so a long list only ever grows downward from the field.
                    .frame(
                        width: effectiveCommandPaletteWidth,
                        height: alborStackHeight,
                        alignment: .top
                    )

                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
            }
            // Albor: opened from the address field, the panel sits on the field (Dia-style).
            .offset(alborAnchorOffset)

        }
        .allowsHitTesting(isVisible)
        .opacity(isVisible ? 1.0 : 0.0)
        .onChange(of: commandPalette.isVisible) { _, newVisible in
            if newVisible {
                lookupAvailable = browserManager.lookupManager.isAvailable(in: windowState)
                searchManager.setTabs(browserManager.tabs, window: windowState)
                searchManager.setHistoryManager(browserManager.historyManager)
                searchManager.updateSpaceContext()

                text = commandPalette.prefilledText
                userTypedText = commandPalette.prefilledText
                // A Shift let go while another app was in front never reported its release.
                shiftHeld = NSEvent.modifierFlags.contains(.shift)
                if commandPalette.prefilledText.isEmpty {
                    searchManager.showOpenTabs()
                }

                let inline = commandPalette.alborInline
                DispatchQueue.main.async {
                    isSearchFocused = true
                    DispatchQueue.main.async {
                        NSApplication.shared.sendAction(
                            // Albor: carrying on typing from the field, the caret goes after the
                            // text; a selected first letter would be replaced by the second.
                            inline ? #selector(NSResponder.moveToEndOfDocument(_:)) : #selector(NSText.selectAll(_:)),
                            to: nil,
                            from: nil
                        )
                    }
                }
            } else {
                isSearchFocused = false
                searchManager.clearSuggestions()
                text = ""
                userTypedText = ""
                activeSiteSearch = nil
                selectedSuggestionIndex = -1
            }
        }
        .onChange(of: windowState.spaceID) { _, _ in
            if commandPalette.isVisible {
                searchManager.updateSpaceContext()
                searchManager.clearSuggestions()
            }
        }
        .onChange(of: searchManager.suggestions.count) { _, _ in
            let count = visibleSuggestions.count
            if count == 0 {
                selectedSuggestionIndex = -1
            } else if selectedSuggestionIndex >= count {
                // Never onto the Look It Up row, where Return would start a lookup nobody chose.
                selectedSuggestionIndex = count - 1 == lookupRowIndex ? -1 : count - 1
            }
        }
        .onChange(of: commandPalette.prefilledText) { _, newValue in
            if isVisible {
                text = newValue
                userTypedText = newValue
                DispatchQueue.main.async {
                    isSearchFocused = true
                }
            }
        }
    }

    // MARK: - Suggestions List Subview
    private struct CommandPaletteSuggestionsListView: View {
        let suggestions: [SearchManager.SearchSuggestion]
        let selectedIndex: Int
        /// The row that is Look It Up for the typed text, when there is one.
        let lookupIndex: Int?
        /// Albor: the row Return takes (the typed text, a Top Hit or a quick site search).
        let typedIndex: Int
        /// Albor: rows above the groups (a leading tab, the typed row, Look It Up, the plain search).
        let topRows: Int
        @Binding var hoveredIndex: Int?
        let onSelect: (Int) -> Void

        /// Albor Smart Search: the group a row belongs to, for its caption; nil for the top rows.
        private func group(_ index: Int) -> String? {
            guard index >= topRows else { return nil }
            let row = suggestions[index]
            switch row.type {
            case .tab: return "Tabs"
            case .history: return "Bookmarks & History"
            case .url, .search:
                return row.isBookmark || row.isPast ? "Bookmarks & History" : "Search Suggestions"
            }
        }

        var body: some View {
            LazyVStack(spacing: 5) {
                ForEach(suggestions.indices, id: \.self) { index in
                    let suggestion = suggestions[index]
                    let isHovered = hoveredIndex == index
                    if let title = group(index), index == 0 || group(index - 1) != title {
                        Text(title)
                            .font(NookDesign.Font.captionStrong)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.top, 4)
                    }
                    // Rows keep the text roles on a neutral fill, so the chosen row reads on any accent.
                    row(for: suggestion, isSelected: false, isLookup: index == lookupIndex,
                        isTopHit: index == typedIndex && suggestion.isBookmark)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 11)
                        .background(
                            selectedIndex == index
                                ? NookDesign.Surface.fillPressed
                                : isHovered
                                    ? NookDesign.Surface.fill
                                    : .clear
                        )
                        .clipShape(
                            NookDesign.Radius.shape(NookDesign.Radius.sm)
                        )
                        .font(NookDesign.Font.label)
                        .foregroundStyle(.primary)
                        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                        .onHoverTracking { hovering in
                            withAnimation(NookDesign.Motion.hover(hovering)) {
                                if hovering {
                                    hoveredIndex = index
                                } else {
                                    hoveredIndex = nil
                                }
                            }
                        }
                        .onTapGesture { onSelect(index) }
                }
            }
        }

        @ViewBuilder
        private func row(
            for suggestion: SearchManager.SearchSuggestion,
            isSelected: Bool,
            isLookup: Bool,
            isTopHit: Bool = false
        ) -> some View {
            if let label = suggestion.label {
                // Albor Smart Search: a bookmark (star) or a quick site search, with its site.
                HStack(spacing: 12) {
                    Image(systemName: suggestion.icon ?? "link")
                        .font(.system(size: 13))
                        .foregroundStyle(suggestion.isBookmark ? NookDesign.Surface.dawn : Color.secondary)
                        .frame(width: 24, height: 24)
                    Text(label).font(NookDesign.Font.label).lineLimit(1)
                    if let host = URL(string: suggestion.text)?.host?.replacingOccurrences(of: "www.", with: ""),
                       !label.lowercased().hasPrefix(host.lowercased()) {
                        Text(host)
                            .font(NookDesign.Font.secondary).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if isTopHit { PaletteKeyHint(label: "Top Hit", key: "⏎") }
                }
            } else {
            switch suggestion.type {
            case .search where isLookup:
                HStack(spacing: NookDesign.Spacing.md) {
                    GenericSuggestionItem(
                        icon: Image(systemName: "sparkle.magnifyingglass"),
                        text: suggestion.text,
                        isSelected: isSelected
                    )
                    PaletteKeyHint(label: "Look It Up", key: "⇧⏎")
                }
            case .tab(let tab):
                TabSuggestionItem(tab: tab, isSelected: isSelected)
            case .history(let entry):
                HistorySuggestionItem(entry: entry, isSelected: isSelected)
            case .url:
                GenericSuggestionItem(
                    icon: Image(systemName: "link"),
                    text: suggestion.text,
                    isSelected: isSelected
                )
            case .search:
                GenericSuggestionItem(
                    icon: Image(systemName: suggestion.isPast ? "clock.arrow.circlepath" : "magnifyingglass"),
                    text: suggestion.text,
                    isSelected: isSelected
                )
            }
            }
        }
    }

    private func handleReturn() {
        if AlborFeatures.askAlbor, commandPalette.alborAskMode {
            alborAsk(text)
            return
        }
        // Albor: a command word alone goes there (Search's address bar commands).
        if selectedSuggestionIndex < 0, alborCommand(text) { return }
        if let site = activeSiteSearch {
            let query: String
            if selectedSuggestionIndex >= 0 && selectedSuggestionIndex < visibleSuggestions.count {
                query = visibleSuggestions[selectedSuggestionIndex].text
            } else {
                query = text
            }
            guard !query.isEmpty else { return }
            let navigateURL: String
            if let url = site.searchURL(for: query) {
                navigateURL = url.absoluteString
            } else {
                // Fallback: search on the site's domain directly
                navigateURL = "https://\(site.domain)/search?q=\(query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query)"
            }
            if let url = URL(string: navigateURL) {
                open(url)
            }
            text = ""
            activeSiteSearch = nil
            selectedSuggestionIndex = -1
            commandPalette.close()
            return
        }

        if selectedSuggestionIndex >= 0
            && selectedSuggestionIndex < visibleSuggestions.count
        {
            selectRow(selectedSuggestionIndex)
        } else if !visibleSuggestions.isEmpty {
            // The top row: a leading tab, what was typed, or with nothing typed the most recent tab.
            selectRow(0)
        }
    }

    /// Return, Tab or a click on a row: the Look It Up row starts a lookup, any other opens.
    private func selectRow(_ index: Int) {
        guard visibleSuggestions.indices.contains(index) else { return }
        let suggestion = visibleSuggestions[index]
        if index == lookupRowIndex {
            startLookup(suggestion.text)
        } else {
            selectSuggestion(suggestion)
        }
    }

    /// Draws the Look It Up row selected once Shift has stayed down a beat, so a capital does not flash it.
    private func holdShift(_ down: Bool) {
        shiftHold?.cancel()
        shiftHeld = false
        guard down else { return }
        shiftHold = Task { @MainActor in
            try? await Task.sleep(for: Self.shiftHoldDelay)
            if !Task.isCancelled { shiftHeld = true }
        }
    }

    private func startLookup(_ request: String) {
        browserManager.lookupManager.start(request, in: windowState)
        text = ""
        selectedSuggestionIndex = -1
        commandPalette.close()
    }

    private func selectSuggestion(_ suggestion: SearchManager.SearchSuggestion)
    {
        switch suggestion.type {
        case .tab(let match):
            browserManager.tabs.select(match.itemID, in: windowState)
        case .history(let historyEntry):
            open(historyEntry.url)
        case .url, .search:
            // A page another window holds is not navigated from here; the text opens a new tab.
            if commandPalette.shouldNavigateCurrentTab, let session = browserManager.tabs.controllableSession(in: windowState) {
                session.navigate(to: suggestion.text)
            } else {
                // Normalize the URL/search query first, then create the tab with
                // the correct URL so the webview loads it directly without a race.
                let template = browserManager.nookSettings?.resolvedSearchEngineTemplate ?? SearchProvider.google.queryTemplate
                let resolved = normalizeURL(suggestion.text, queryTemplate: template)
                if let url = URL(string: resolved) {
                    browserManager.tabs.open(url: url, in: windowState, placement: .newTab)
                }
            }
            alborRemember(suggestion)
        }

        text = ""
        activeSiteSearch = nil
        selectedSuggestionIndex = -1
        commandPalette.close()
    }

    /// Loads `url` in the selected page when the palette was opened to navigate it, else in a new tab.
    private func open(_ url: URL) {
        let navigateCurrent = commandPalette.shouldNavigateCurrentTab && windowState.selectedItemID != nil
        browserManager.tabs.open(url: url, in: windowState, placement: navigateCurrent ? .replaceCurrent : .newTab)
    }

    /// Makes the inline completion the field's text. False when none is showing.
    private func acceptInlineCompletion() -> Bool {
        guard let host = autofillTarget else { return false }
        text = host
        return true
    }

    private var caretIsAtEnd: Bool {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return true }
        return editor.selectedRange().location >= (editor.string as NSString).length
    }

    private func navigateSuggestions(direction: Int) {
        let maxIndex = visibleSuggestions.count - 1

        // Row 0 is the Return row, which index -1 already stands for.
        if direction > 0 {
            guard maxIndex >= 1 else { return }
            selectedSuggestionIndex = min(max(selectedSuggestionIndex, 0) + 1, maxIndex)
        } else {
            selectedSuggestionIndex = selectedSuggestionIndex <= 1 ? -1 : selectedSuggestionIndex - 1
        }

        // The field shows the selected row, and keeps the typed text on the Return and Look It Up rows.
        let shown = selectedSuggestionIndex >= 0 && selectedSuggestionIndex < visibleSuggestions.count
            && selectedSuggestionIndex != lookupRowIndex
            ? displayTextForSuggestion(visibleSuggestions[selectedSuggestionIndex]) : userTypedText
        // onChange clears the flag, and it runs only when the text changes.
        guard shown != text else { return }
        isNavigatingSuggestion = true
        text = shown
    }

    private func stripScheme(_ urlString: String) -> String {
        for prefix in ["https://", "http://"] {
            if urlString.hasPrefix(prefix) {
                return String(urlString.dropFirst(prefix.count))
            }
        }
        return urlString
    }

    private func displayTextForSuggestion(_ suggestion: SearchManager.SearchSuggestion) -> String {
        switch suggestion.type {
        case .tab(let tab):
            return stripScheme(tab.url.absoluteString)
        case .history(let entry):
            return stripScheme(entry.url.absoluteString)
        case .url, .search:
            return suggestion.text
        }
    }

    /// Albor: "settings", "history", "downloads", "archive", "spaces", "notes" or "new tab" typed
    /// alone opens that place instead of searching for the word. True when it did.
    private func alborCommand(_ raw: String) -> Bool {
        let word = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let library: [String: NookWeb.SidebarMenuTab] = ["history": .history, "downloads": .downloads, "archive": .archive,
                                                 "spaces": .spaces, "library": .history]
        if ["settings", "preferences", "prefs"].contains(word) {
            commandPalette.close()
            browserManager.openSettings(tab: .general)
        } else if let tab = library[word] {
            commandPalette.close()
            windowState.sidebarMenuSelectedTab = tab
            LibraryMotion.present(windowState)
        } else if word == "notes" {
            commandPalette.close()
            withAnimation(NookDesign.Motion.standard) { AlborWindowUI.of(windowState.id).notesOpen = true }
        } else if word == "new tab" || word == "newtab" {
            commandPalette.close()
            AlborNewTab.open(in: windowState, tabs: browserManager.tabs)
        } else {
            return false
        }
        text = ""
        return true
    }

    /// Albor: sends the question to Albor AI in the side panel (Dia's Ask), or leaves it in the
    /// chat field when no assistant is set up yet.
    private func alborAsk(_ question: String) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        commandPalette.close()
        // Albor (28 Nov 2026): answers open as a full page in the page card, not the side panel.
        withAnimation(NookDesign.Motion.standard) { AlborWindowUI.of(windowState.id).askOpen = true }
        if AlborAgent.isConnected {
            Task { await aiService.sendMessage(question, windowState: windowState, useAgent: true) }
        } else {
            windowState.agentDraft = question
        }
    }

    /// Globe once Return would navigate, which includes the case where only the inline
    /// completion makes it a URL.
    private var leadingIconName: String {
        if commandPalette.alborAskMode { return "sparkle" }   // Albor: Ask mode
        guard activeSiteSearch == nil else { return "magnifyingglass" }
        return isLikelyURL(text) || autofillTarget != nil ? "globe" : "magnifyingglass"
    }

    /// Host that what was typed completes to, while it still prefixes it.
    private var completionHost: String? {
        // No completion under a leading tab: Return switches to the tab.
        guard activeSiteSearch == nil, leadTab == nil,
              !completionSuppressed,
              !userTypedText.isEmpty,
              let host = searchManager.autofillHost,
              host.count > userTypedText.count,
              host.lowercased().hasPrefix(userTypedText.lowercased()) else { return nil }
        return host
    }

    /// The completion shown in the field. Nil while a suggestion is selected by hand, since the
    /// field then holds that row's text instead.
    private var autofillTarget: String? {
        guard selectedSuggestionIndex == -1, text == userTypedText else { return nil }
        return completionHost
    }

    /// Albor: teaches AlborQueryMemory what was searched or typed. Not from a private window,
    /// and not a site search (that query belongs to the site, not the engine).
    private func alborRemember(_ suggestion: SearchManager.SearchSuggestion) {
        guard !windowState.isIncognito, activeSiteSearch == nil else { return }
        switch suggestion.type {
        case .search:
            AlborQueryMemory.shared.recordSearch(suggestion.text)
        case .url:
            if let url = URL(string: normalizeURL(suggestion.text, queryTemplate: SearchProvider.google.queryTemplate)) {
                AlborQueryMemory.shared.recordHost(of: url)
            }
        default:
            break
        }
    }

    /// Shift-Delete on a history row forgets that page and puts the typed text back.
    private func removeSelectedHistoryRow() -> Bool {
        guard selectedSuggestionIndex >= 0, selectedSuggestionIndex < visibleSuggestions.count else { return false }
        // Albor: a past search row is forgotten the same way.
        let row = visibleSuggestions[selectedSuggestionIndex]
        if case .search = row.type, row.isPast {
            AlborQueryMemory.shared.forgetSearch(row.text)
            selectedSuggestionIndex = -1
            text = userTypedText
            searchManager.searchSuggestions(for: userTypedText)
            return true
        }
        guard case .history(let entry) = row.type else { return false }
        browserManager.historyManager.deleteHistoryEntry(entry.id)
        selectedSuggestionIndex = -1
        text = userTypedText
        searchManager.searchSuggestions(for: userTypedText)
        return true
    }

    private var inlineCompletionSuffix: String? {
        autofillTarget.map { String($0.dropFirst(text.count)) }
    }
}


// MARK: - Albor inline field

/// The new tab page's field, grown: its metrics, so the text and icon don't move when it opens.
enum AlborInlineField {
    static let height: CGFloat = 44                         // AlborNewTab.field
    static let inset: CGFloat = NookDesign.Radius.control   // AlborNewTab.fieldRadius, its side padding
    static let spacing: CGFloat = NookDesign.Spacing.md
}

/// The palette's surface: thick glass as a floating panel, or the field's own soft control look
/// (opaque, the space colour's hairline) with a lift once it has grown.
private struct AlborPaletteSurface: ViewModifier {
    let inline: Bool
    let radius: CGFloat
    @Environment(\.alborSpaceTint) private var spaceTint

    func body(content: Content) -> some View {
        if inline {
            let shape = NookDesign.Radius.shape(NookDesign.Radius.control)
            content
                .background {
                    shape.fill(NookDesign.Surface.control(tint: spaceTint))
                        .overlay(shape.strokeBorder(NookDesign.Surface.controlEdge(tint: spaceTint), lineWidth: NookDesign.Size.hairlineWidth))
                        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
                }
                .clipShape(shape)
        } else {
            content.nookFloatingSurface(in: NookDesign.Radius.shape(radius), thick: true)  // Albor: thick glass
        }
    }
}
