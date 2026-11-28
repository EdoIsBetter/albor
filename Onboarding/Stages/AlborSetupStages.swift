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

    /// Writes the draft to the first regular space (the one imports went into).
    @MainActor func save(to tabs: TabsController) {
        guard let space = tabs.orderedSpaces.first(where: { !$0.isAgent }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        tabs.updateSpace(space.id, name: trimmed.isEmpty ? "Personal" : trimmed, icon: icon,
                         accentHex: SpaceTheme.accentColor(theme.points[0]).hex)
        tabs.setTheme(theme, forSpace: space.id)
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
            HStack(alignment: .top, spacing: 24) {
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

                // The same editor as Settings › Spaces: colour, Colour strength (how much of the
                // desktop shows through), grain and texture.
                SpaceThemePanel(theme: $draft.theme)
                    .background(.white.opacity(0.06), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
            }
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
                                .background(selected ? NookDesign.Surface.primary(tint: spaceTint) : Color.white.opacity(0.10), in: Capsule())
                                .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0.3 : 0.1), lineWidth: 1))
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


/// Onboarding: connect your own agent, or skip. Albor AI on the Mac works either way.
struct AgentStage: View {
    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Text("Bring your own agent")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Albor AI already runs on this Mac for quick things. Connect Claude, ChatGPT or Gemini to search the web and take on bigger tasks. You can skip this and do it later in Settings › AI.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
            }
            AlborAgentConnect()
                .padding(20)
                .frame(width: 560)
                .background(.white.opacity(0.07), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
                .overlay(NookDesign.Radius.shape(NookDesign.Radius.lg).strokeBorder(.white.opacity(0.1), lineWidth: 1))
        }
    }
}
