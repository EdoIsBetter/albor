// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSetupStages.swift
//  Albor
//
//  Onboarding (28 Nov 2026): make your first space (a preset to start from, then its name, icon,
//  colour, how see-through it is and its texture), and pick the tab layout and search engine.
//

import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb
import SwiftUI

/// The first space as it's being made; written to the space when onboarding moves on.
struct FirstSpaceDraft {
    var name = "Personal"
    var icon = "house.fill"
    var theme = SpaceTheme(points: [SpaceTheme.Point(hue: 55, saturation: 0.55)])

    struct Preset: Identifiable {
        let name: String
        let icon: String
        let hue: Double
        var id: String { name }
    }

    static let presets: [Preset] = [
        Preset(name: "Personal", icon: "house.fill", hue: 55),
        Preset(name: "Work", icon: "briefcase.fill", hue: 250),
        Preset(name: "School", icon: "graduationcap.fill", hue: 150),
        Preset(name: "Creative", icon: "paintpalette.fill", hue: 330),
    ]

    mutating func apply(_ preset: Preset) {
        name = preset.name
        icon = preset.icon
        var next = SpaceTheme(points: [SpaceTheme.Point(hue: preset.hue, saturation: 0.55)])
        next.grain = theme.grain
        next.overlay = theme.overlay
        next.intensity = theme.intensity
        theme = next
    }


}

struct FirstSpaceStage: View {
    @Binding var draft: FirstSpaceDraft
    @Environment(\.alborSpaceTint) private var spaceTint
    @State private var showIcons = false

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text("Make your first space")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Spaces keep tabs apart: one for home, one for work. You can add more any time.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
            }
            VStack(alignment: .leading, spacing: 16) {
                Text("Start from").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(FirstSpaceDraft.presets) { preset in presetButton(preset) }
                }
                Text("Name and icon").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 4)
                HStack(spacing: 10) {
                    Button { showIcons = true } label: {
                        SpaceIcon(draft.icon)
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.14), in: NookDesign.Radius.shape(NookDesign.Radius.control))
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil.circle.fill").font(.system(size: 14))
                                    .foregroundStyle(.white, .black.opacity(0.5)).offset(x: 4, y: 4)
                            }
                    }
                    .buttonStyle(.plain)
                    .help("Choose an icon")
                    .popover(isPresented: $showIcons, arrowEdge: .bottom) {
                        SpaceIconPicker(icon: $draft.icon) { showIcons = false }
                    }
                    TextField("Space name", text: $draft.name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(.white.opacity(0.10), in: NookDesign.Radius.shape(NookDesign.Radius.control))
                }
            }
            .frame(width: 280)
        }
    }

    private func presetButton(_ preset: FirstSpaceDraft.Preset) -> some View {
        let selected = draft.name == preset.name && draft.icon == preset.icon
        let tint = Color(hex: SpaceTheme.swatchColor(SpaceTheme.Point(hue: preset.hue, saturation: 0.55)).hex)
        return Button { withAnimation(NookDesign.Motion.quick) { draft.apply(preset) } } label: {
            HStack(spacing: 8) {
                Image(systemName: preset.icon).font(.system(size: 13, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(tint.opacity(0.85), in: Circle())
                    .foregroundStyle(.black.opacity(0.7))
                Text(preset.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(.white.opacity(selected ? 0.2 : 0.08), in: NookDesign.Radius.shape(NookDesign.Radius.control))
            .overlay(NookDesign.Radius.shape(NookDesign.Radius.control).strokeBorder(selected ? (spaceTint ?? .white) : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }
}

struct LayoutAndSearchStage: View {
    @Environment(\.nookSettings) private var nookSettings
    @Environment(\.alborSpaceTint) private var envTint
    private var spaceTint: Color { envTint ?? .white }
    @AppStorage(AlborTabLayout.key) private var tabLayout = AlborTabLayout.sidebar.rawValue

    private let engines: [SearchProvider] = [.google, .duckDuckGo, .bing, .brave, .ecosia, .kagi, .perplexity]

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 18) {
                Text("How do you like your tabs?")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                HStack(spacing: 24) {
                    AlborPreviewChoice("Down the side", selected: tabLayout != AlborTabLayout.top.rawValue, ring: spaceTint,
                                       action: { tabLayout = AlborTabLayout.sidebar.rawValue }) {
                        AlborWindowSketch(tabs: .side, tint: spaceTint).frame(width: 220)
                    }
                    AlborPreviewChoice("Across the top", selected: tabLayout == AlborTabLayout.top.rawValue, ring: spaceTint,
                                       action: { tabLayout = AlborTabLayout.top.rawValue }) {
                        AlborWindowSketch(tabs: .top, favoritesBar: true, tint: spaceTint).frame(width: 220)
                    }
                }
            }
            VStack(spacing: 12) {
                Text("Search with")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                HStack(spacing: 8) {
                    ForEach(engines) { engine in
                        let selected = nookSettings.searchEngineId == engine.rawValue
                        Button { nookSettings.searchEngineId = engine.rawValue } label: {
                            Text(engine.displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14).frame(height: 32)
                                .background {
                                    if selected { Capsule().fill(NookDesign.Surface.primary(tint: spaceTint)) }
                                    else { Color.clear.nookFrostedControl(in: Capsule()).environment(\.colorScheme, .dark) }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("You can change both in Settings later.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private func layoutOption(image: String, label: String, value: String) -> some View {
        let selected = tabLayout == value
        return Button { tabLayout = value } label: {
            VStack(spacing: 10) {
                LayoutSketch(top: value == AlborTabLayout.top.rawValue)
                    .frame(width: 200, height: 140)
                    .overlay {
                        NookDesign.Radius.shape(NookDesign.Radius.md)
                            .strokeBorder(.white, lineWidth: selected ? 3 : 0)
                    }
                Text(label)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.7))
            }
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.1), value: selected)
    }
}

/// A small drawing of the window with tabs down the side or across the top.
private struct LayoutSketch: View {
    let top: Bool

    var body: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.md)
        ZStack(alignment: .topLeading) {
            shape.fill(.white.opacity(0.10))
            if top {
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        lights
                        ForEach(0..<4, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 4).fill(.white.opacity(i == 1 ? 0.55 : 0.25)).frame(height: 12)
                        }
                    }
                    page
                }
                .padding(8)
            } else {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 5) {
                        lights
                        ForEach(0..<5, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 4).fill(.white.opacity(i == 1 ? 0.55 : 0.25)).frame(height: 10)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: 50)
                    page
                }
                .padding(8)
            }
        }
        .clipShape(shape)
    }

    private var lights: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in Circle().fill(.white.opacity(0.4)).frame(width: 6, height: 6) }
        }
        .padding(.trailing, 4)
    }

    private var page: some View {
        RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.18))
    }
}


struct FirstSpaceColorStage: View {
    let name: String?
    @Binding var theme: SpaceTheme

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("Choose your space colours")
                    .font(.system(size: 22, weight: .semibold))
                Text(name.flatMap { $0.isEmpty ? nil : $0 } ?? "First space")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
            }
            SpaceThemePanel(theme: $theme, wide: true)
                .background(.black.opacity(0.20), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        }
        .foregroundStyle(.white)
    }

}

struct PinnedTabsStage: View {
    struct Site: Identifiable {
        let name: String
        let address: String
        let logo: String
        var id: String { address }
        var url: URL { URL(string: address)! }
    }

    // Bundled site marks from https://github.com/gilbarbara/logos.
    static let sites = [
        Site(name: "Gmail", address: "https://mail.google.com/", logo: "gmail"),
        Site(name: "Calendar", address: "https://calendar.google.com/", logo: "calendar"),
        Site(name: "Drive", address: "https://drive.google.com/", logo: "drive"),
        Site(name: "YouTube", address: "https://www.youtube.com/", logo: "youtube"),
        Site(name: "Notion", address: "https://www.notion.so/", logo: "notion"),
        Site(name: "GitHub", address: "https://github.com/", logo: "github"),
    ]

    @Binding var selected: Set<URL>

    var body: some View {
        VStack(spacing: 16) {
            Text("Pick your pinned tabs")
                .font(.system(size: 22, weight: .semibold))
            Text("Choose sites to keep at the top of your first space.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(Self.sites) { site in
                    let isSelected = selected.contains(site.url)
                    Button {
                        withAnimation(NookDesign.Motion.quick) {
                            if isSelected { selected.remove(site.url) } else { selected.insert(site.url) }
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Image("OnboardingLogo-" + site.logo)
                                .resizable()
                                .renderingMode(site.logo == "github" ? .template : .original)
                                .foregroundStyle(.white)
                                .scaledToFit()
                                .frame(width: 36, height: 36)
                                .frame(maxWidth: .infinity, minHeight: 62)
                                .background(.white.opacity(isSelected ? 0.16 : 0.08),
                                            in: NookDesign.Radius.shape(NookDesign.Radius.lg))
                                .modifier(AlborTileGlass(on: isSelected))
                            Text(site.name)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .frame(width: 460)
        }
        .foregroundStyle(.white)
    }
}

// MARK: - Your spaces (after an import)

/// Albor (owner, 4 Dec 2026): when onboarding already has several spaces (a Dia or multi-profile
/// Chrome import), step 2 lets people pick each one's icon and rename it, in place of "Make your
/// first space". Spaces still on the plain dot get an icon guessed from their name to start with.
/// Spacing: rows 44 tall (icon tile 44, r control; name field 44), 10 between, list ≤ 5 rows then scrolls.
struct ImportedSpacesStage: View {
    @EnvironmentObject var browserManager: BrowserManager
    private var spaces: [SpaceRecord] { browserManager.tabs.orderedSpaces.filter { !$0.isAgent } }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text("Your spaces")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Pick an icon for each, and rename any you like.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
            }
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(spaces) { space in ImportedSpaceRow(space: space) }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.never)
            .frame(width: 420)
            .frame(maxHeight: 44 * 5 + 10 * 4 + 4)
            .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear(perform: suggestIcons)
    }

    /// Spaces still on the plain dot get a first guess from their name; anything picked stays.
    private func suggestIcons() {
        for space in spaces where SpaceIcon.isDot(space.icon) {
            if let guess = Self.guess(for: space.name) {
                browserManager.tabs.updateSpace(space.id, name: nil, icon: guess, accentHex: nil)
            }
        }
    }

    /// Words in a space's name → an SF Symbol. Nil leaves the dot.
    static func guess(for name: String) -> String? {
        let words = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let table: [([String], String)] = [
            (["work", "office", "job", "business", "company", "team"], "briefcase.fill"),
            (["school", "isa", "uni", "university", "college", "class", "study", "homework", "ib"], "graduationcap.fill"),
            (["personal", "home", "me", "private", "family", "edo", "edoardo"], "house.fill"),
            (["shop", "shopping", "shoes", "store", "buy"], "bag.fill"),
            (["claude", "ai", "chatgpt", "gpt", "gemini"], "sparkles"),
            (["dev", "code", "coding", "github", "programming"], "chevron.left.forwardslash.chevron.right"),
            (["music", "spotify", "songs"], "music.note"),
            (["game", "games", "gaming"], "gamecontroller.fill"),
            (["travel", "trip", "holiday", "vacation"], "airplane"),
            (["money", "finance", "bank", "budget"], "creditcard.fill"),
            (["news", "read", "reading"], "newspaper.fill"),
            (["design", "art", "edit", "video", "photo"], "paintpalette.fill"),
            (["fitness", "gym", "sport", "sports", "health"], "figure.run"),
            (["social", "friends", "chat"], "bubble.left.and.bubble.right.fill"),
        ]
        for (keys, symbol) in table where words.contains(where: keys.contains) { return symbol }
        return nil
    }
}

private struct ImportedSpaceRow: View {
    @EnvironmentObject var browserManager: BrowserManager
    let space: SpaceRecord
    @State private var name = ""
    @State private var showIcons = false

    var body: some View {
        HStack(spacing: 10) {
            Button { showIcons = true } label: {
                SpaceIcon(space.icon)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(space.accentColor.opacity(0.35), in: NookDesign.Radius.shape(NookDesign.Radius.control))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil.circle.fill").font(.system(size: 14))
                            .foregroundStyle(.white, .black.opacity(0.5)).offset(x: 4, y: 4)
                    }
            }
            .buttonStyle(.plain)
            .help("Choose an icon")
            .popover(isPresented: $showIcons, arrowEdge: .bottom) {
                SpaceIconPicker(icon: Binding(
                    get: { space.icon },
                    set: { browserManager.tabs.updateSpace(space.id, name: nil, icon: $0, accentHex: nil) }
                )) { showIcons = false }
            }
            TextField("Space name", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(.white.opacity(0.10), in: NookDesign.Radius.shape(NookDesign.Radius.control))
                .onChange(of: name) { _, value in
                    let trimmed = value.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty, trimmed != space.name {
                        browserManager.tabs.updateSpace(space.id, name: trimmed, icon: nil, accentHex: nil)
                    }
                }
        }
        .onAppear { name = space.name }
    }
}
