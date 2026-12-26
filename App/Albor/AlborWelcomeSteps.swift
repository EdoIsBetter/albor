// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWelcomeSteps.swift
//  Albor
//
//  The welcome's switches and its two choices (AlborWelcomePage.swift).
//

import SwiftUI
import NookBlocker
import NookDesign
import NookSettings
import NookUI
import NookWeb

// MARK: - 3. Already on

struct AlborWelcomeSwitches: View {
    private static let cookieList = "ublock-annoyances-cookies.txt"
    private static let cookiesTurnedOnKey = "albor.welcome.cookiesOn"

    let width: CGFloat
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(\.nookSettings) private var settings
    /// The picture shows the page as it comes first, then loses what is blocked.
    @State private var cleared = NookDesign.Motion.isReduced

    private var ads: Bool { settings.adBlockerEnabled }
    private var cookies: Bool { ads && settings.enabledOptionalFilterLists.contains(Self.cookieList) }
    private var sleeps: Bool { settings.tabManagementMode != .never }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AlborWelcomeHeading(title: "Already on for you.", line: "Turn off anything you\u{2019}d rather not have.")
            HStack(alignment: .center, spacing: 32) {
                VStack(spacing: 8) {
                    row("Block ads and trackers", "Pages load faster, and fewer companies follow you.",
                        Binding(get: { ads }, set: { settings.adBlockerEnabled = $0; applyBlocker(recompile: false) }))
                    row("Hide cookie banners", "Most are gone before you see them.",
                        Binding(get: { cookies }, set: { setCookies($0) }))
                        .disabled(!ads)
                    row("Sleep tabs you\u{2019}re not using", "Your Mac stays quick. They wake when you click.",
                        Binding(get: { sleeps }, set: { cleared = true; settings.tabManagementMode = $0 ? .standard : .never }))
                }
                AlborWelcomePicture(noAds: cleared && ads, noBanner: cleared && cookies, asleep: cleared && sleeps)
                    .frame(width: min(300, max(200, width * 0.42)))
            }
            .frame(maxWidth: 820)
            .padding(.bottom, 26)
            .alborArrives(1)
            AlborWelcomeButtons()
        }
        .onAppear(perform: turnCookiesOnOnce)
        .task {
            try? await Task.sleep(for: .milliseconds(1300))
            withAnimation(NookDesign.Motion.spring) { cleared = true }
        }
    }

    private func row(_ title: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(.primary.opacity(0.68))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(AlborWelcomeSwitchStyle())
    }

    /// The heading says they're already on, so for a new person they are. Once only.
    private func turnCookiesOnOnce() {
        guard !UserDefaults.standard.bool(forKey: Self.cookiesTurnedOnKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.cookiesTurnedOnKey)
        if !settings.enabledOptionalFilterLists.contains(Self.cookieList) { setCookies(true) }
    }

    private func setCookies(_ on: Bool) {
        withAnimation(NookDesign.Motion.spring) {
            cleared = true
            settings.enabledOptionalFilterLists.removeAll { $0 == Self.cookieList }
            if on { settings.enabledOptionalFilterLists.append(Self.cookieList) }
        }
        applyBlocker(recompile: true)
    }

    /// As Settings does both, but waiting out a compile in progress: the blocker ignores a change
    /// that arrives during one. A recompile downloads a list it doesn't have yet.
    private func applyBlocker(recompile: Bool) {
        cleared = true
        let blocker = browserManager.contentBlockerManager
        let settings = settings
        blocker.filterListManager.enabledOptionalFilterListFilenames = Set(settings.enabledOptionalFilterLists)
        Task {
            while blocker.isCompiling { try? await Task.sleep(for: .milliseconds(300)) }
            blocker.setEnabled(settings.adBlockerEnabled)
            guard recompile else { return }
            while blocker.isCompiling { try? await Task.sleep(for: .milliseconds(300)) }
            await blocker.recompileFilterLists()
        }
    }
}

private struct AlborWelcomeSwitchStyle: ToggleStyle {
    @Environment(\.alborWelcomeLook) private var look
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.xl)
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 16) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                Capsule().fill(configuration.isOn ? look.action : Color.primary.opacity(0.18))
                    .frame(width: 40, height: 24)
                    .overlay(alignment: .leading) {
                        Circle().fill(.white).frame(width: 20, height: 20)
                            .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                            .offset(x: configuration.isOn ? 18 : 2)
                    }
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(look.faint, in: shape)
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .animation(NookDesign.Motion.spring, value: configuration.isOn)
    }
}

/// A small page that loses its adverts, then its cookie banner, while the tabs not in use doze off.
private struct AlborWelcomePicture: View {
    let noAds: Bool
    let noBanner: Bool
    let asleep: Bool
    @Environment(\.alborWelcomeLook) private var look
    private static let strip: CGFloat = 26

    /// Each part a moment after the last, so the page tidies itself rather than jumping.
    private func settle(_ delay: Double) -> Animation {
        NookDesign.Motion.isReduced ? .linear(duration: 0) : .interpolatingSpring(Spring(response: 0.5, dampingRatio: 0.86)).delay(delay)
    }

    var body: some View {
        let tops: [CGFloat] = noAds ? [46, 64, 82, 204, 222, 102] : [110, 128, 146, 214, 232, 264]
        GeometryReader { geo in
            let wide = geo.size.width - 32
            ZStack(alignment: .topLeading) {
                Color(white: 0.985)
                line(top: 18, width: geo.size.width * 0.56, height: 12)
                advert(top: 42, width: wide, height: 54)
                line(top: tops[0], width: wide)
                line(top: tops[1], width: wide)
                line(top: tops[2], width: wide - 64)
                advert(top: 158, width: wide, height: 44)
                line(top: tops[3], width: wide)
                line(top: tops[4], width: wide - 94)
                NookDesign.Radius.shape(8)
                    .fill(LinearGradient(colors: [Color(red: 0.87, green: 0.91, blue: 0.84), Color(red: 0.66, green: 0.81, blue: 0.89)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: wide, height: 92)
                    .offset(x: 16, y: tops[5])
                    .animation(settle(0.2), value: noAds)
            }
            .offset(y: Self.strip)
            .overlay(alignment: .top) { tabStrip }
            .overlay(alignment: .bottom) {
                Text("We value your privacy. Accept 214 partners?")
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.18, green: 0.2, blue: 0.25), in: NookDesign.Radius.shape(NookDesign.Radius.lg - 2))
                    .padding(10)
                    .offset(y: noBanner && !NookDesign.Motion.isReduced ? 24 : 0)
                    .opacity(noBanner ? 0 : 1)
                    .animation(settle(0.35), value: noBanner)
            }
        }
        .frame(height: 264 + Self.strip)
        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.control))
        .accessibilityHidden(true)
    }

    private var tabStrip: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                let dozes = asleep && i > 0
                HStack(spacing: 4) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(look.action.opacity([0.9, 0.7, 0.5][i])).frame(width: 7, height: 7)
                            .opacity(dozes ? 0 : 1)
                        AlborIcon(.moon, size: 9).foregroundStyle(.black.opacity(0.55))
                            .scaleEffect(dozes ? 1 : 0.4).opacity(dozes ? 1 : 0)
                    }
                    .frame(width: 9, height: 9)
                    Capsule().fill(.black.opacity(dozes ? 0.13 : 0.3)).frame(height: 4)
                }
                .padding(.horizontal, 6)
                .frame(height: 16)
                .background(.white.opacity(i == 0 ? 1 : dozes ? 0.25 : 0.55), in: NookDesign.Radius.shape(5))
                .animation(settle(0.5 + Double(i) * 0.12), value: asleep)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.strip)
        .background { ZStack { Color.white; look.action.opacity(0.3) } }
    }

    private func line(top: CGFloat, width: CGFloat, height: CGFloat = 8) -> some View {
        Capsule().fill(Color(white: 0.84)).frame(width: max(0, width), height: height).offset(x: 16, y: top)
            .animation(settle(top / 1200), value: noAds)
    }

    private func advert(top: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        Text("Advert")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color(red: 0.35, green: 0.25, blue: 0))
            .frame(width: max(0, width), height: height)
            .background(Color(red: 0.95, green: 0.81, blue: 0.45), in: NookDesign.Radius.shape(8))
            .scaleEffect(y: noAds && !NookDesign.Motion.isReduced ? 0.01 : 1, anchor: .top)
            .opacity(noAds ? 0 : 1)
            .offset(x: 16, y: top)
            .animation(settle(top / 1400), value: noAds)
    }
}

// MARK: - 4. Choices

/// Only the glass: Albor AI is no question here (owner, 26 Dec 2026); its switch is in Settings.
struct AlborWelcomeChoices: View {
    @AppStorage(AlborPrefs.Key.liquidGlass) private var glass = true
    @AppStorage(AlborPrefs.Key.liquidGlassTab) private var glassTabs = true
    @AppStorage(AlborPrefs.Key.insteadOfGlass) private var insteadOfGlass = "solid"
    @Environment(\.alborWelcomeLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AlborWelcomeHeading(title: "Glass or solid?",
                                line: "How menus and cards look. Glass lets the page show through. You can change it in Settings.")
            HStack(spacing: 16) {
                choice("Liquid Glass", glass, isGlass: true) { glass = true; glassTabs = true }
                choice("Solid", !glass && insteadOfGlass == "solid", isGlass: false) {
                    insteadOfGlass = "solid"; glass = false; glassTabs = false
                }
            }
            .frame(maxWidth: 560)
            .padding(.bottom, 26)
            .alborArrives(1)
            AlborWelcomeButtons()
        }
    }

    private func choice(_ label: String, _ selected: Bool, isGlass: Bool, action: @escaping () -> Void) -> some View {
        AlborWelcomeChoice(label: label, selected: selected, action: action) { playing in
            AlborMenuPicture(glass: isGlass, playing: playing).frame(height: 140)
        }
    }
}

/// Albor's own menu over its own sky, in the real material (owner, 26 Dec 2026: drawn, it looked like clip art).
private struct AlborMenuPicture: View {
    let glass: Bool
    let playing: Bool
    @State private var drifted = false

    private static let rows: [(AlborIconName, String)] = [(.plus, "New Tab"), (.clock, "History"), (.bookmark, "Bookmarks")]

    var body: some View {
        let shape = NookDesign.Radius.shape(14)
        GeometryReader { geo in
            Image(nsImage: AlborDawnBackdrop.sky).resizable()
                .overlay(alignment: .topLeading) {
                    // The clouds pass under the menu, there and back.
                    Image(nsImage: AlborDawnBackdrop.cloud).resizable()
                        .frame(width: geo.size.width * 2.6, height: geo.size.width * 2.6 * 0.1875)
                        .offset(x: -geo.size.width * (drifted ? 0.5 : 0.1), y: geo.size.height * 0.08)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
        }
        .overlay {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Self.rows, id: \.1) { icon, name in
                    HStack(spacing: 10) {
                        AlborIcon(icon, size: 16)
                        Text(name).font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                }
            }
            .padding(6)
            .frame(width: 164)
            .modifier(Material(glass: glass, shape: shape))
        }
        .onChange(of: playing, initial: true) { _, on in
            guard !NookDesign.Motion.isReduced else { return }
            withAnimation(on ? .easeInOut(duration: 9).repeatForever(autoreverses: true) : .easeInOut(duration: 1.2)) { drifted = on }
        }
        .allowsHitTesting(false)
    }

    /// Not `alborGlass`: each picture keeps its own material, whatever is chosen.
    private struct Material: ViewModifier {
        let glass: Bool
        let shape: RoundedRectangle
        func body(content: Content) -> some View {
            if glass, #available(macOS 26, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                content.background { shape.fill(NookDesign.Surface.raised).shadow(color: .black.opacity(0.22), radius: 10, y: 4) }
            }
        }
    }
}
