// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNewTabCustomize.swift
//  Albor
//
//  The Customize panel, option B (docs/albor/sketches/customize-2.html, owner 6 Dec 2026): three tabs
//  in the app's segmented control, each short enough for a laptop screen.
//   - Page: background as pictures, then what to show as chips.
//   - Widgets: the layout (quiet, columns, lock screen) as small drawings of the page, then the
//     widgets drawn as on the page. Click one to add or remove it.
//   - Browsing: the three glances and the timer in the toolbar. Focus settings stay in the timer.
//  A widget's own settings (weather's city, the countdown's date) and your name are set on the page,
//  by clicking the widget or the greeting.
//

import AppKit
import NookDesign
import NookUI
import SwiftUI
import UniformTypeIdentifiers

struct AlborNewTabCustomize: View {
    @AppStorage("albor.newTab.customizeTab") private var tab = "page"

    var body: some View {
        VStack(alignment: .leading, spacing: AlborCustomizeMetrics.section) {
            Text("New tab").font(NookDesign.Font.title)
            Picker("Section", selection: $tab) {
                Text("Page").tag("page")
                Text("Widgets").tag("widgets")
                Text("Browsing").tag("browsing")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch tab {
            case "widgets": AlborCustomizeWidgets()
            case "browsing": AlborCustomizeBrowsing()
            default: AlborCustomizePage()
            }
        }
        .padding(AlborCustomizeMetrics.padding)
        .frame(width: AlborCustomizeMetrics.width, alignment: .leading)
    }
}

/// Spacing plan for the panel: 300 wide, 16 padding (268 inside), 16 between parts, 8 from a part's
/// label to its content, picture choices 40 tall at radius 8.
enum AlborCustomizeMetrics {
    static let width: CGFloat = 300
    static let padding: CGFloat = 16
    static var inner: CGFloat { width - padding * 2 }
    static let section: CGFloat = 16
    static let labelGap: CGFloat = 8
    static let pictureHeight: CGFloat = 40
    static let pictureRadius: CGFloat = 8
    static let pictureGap: CGFloat = 8
    // Gallery: the page's grid at 0.44 (164 + 16 = 344 → 72 + 10 = 154).
    static let galleryColumn: CGFloat = 72
    static let galleryGap: CGFloat = 10
    static let galleryRowGap: CGFloat = 12
}

// MARK: - Shared pieces

private func partLabel(_ text: String, trailing: String? = nil) -> some View {
    HStack(alignment: .firstTextBaseline) {
        Text(text).font(.system(size: 11, weight: .semibold))
        Spacer(minLength: 0)
        if let trailing { Text(trailing).font(.system(size: 11, weight: .medium)) }
    }
    .foregroundStyle(.secondary)
}

/// A choice shown as a small drawing over its name, ringed when chosen.
private struct PictureChoice<Thumb: View>: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let thumb: () -> Thumb
    @Environment(\.alborSpaceTint) private var tint

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AlborCustomizeMetrics.pictureRadius, style: .continuous)
        Button(action: action) {
            VStack(spacing: 4) {
                thumb()
                    .frame(maxWidth: .infinity)
                    .frame(height: AlborCustomizeMetrics.pictureHeight)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                    // 2 clear, then a 2 ring: concentric at 8 + 2 and 8 + 4.
                    .padding(2)
                    .overlay {
                        if selected {
                            RoundedRectangle(cornerRadius: AlborCustomizeMetrics.pictureRadius + 2, style: .continuous)
                                .strokeBorder(tint.map { NookDesign.Surface.readable($0, minimum: 3) } ?? .accentColor, lineWidth: 2)
                        }
                    }
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A small switch chip, filled while on.
private struct ShowChip: View {
    let title: String
    @Binding var on: Bool
    @Environment(\.alborSpaceTint) private var tint

    var body: some View {
        let accent = tint.map { NookDesign.Surface.readable($0, minimum: 3) } ?? .accentColor
        Button { on.toggle() } label: {
            HStack(spacing: 4) {
                if on { AlborIcon(.check, size: 11) }
                Text(title)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(on ? .primary : .secondary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(on ? accent.opacity(0.34) : Color.primary.opacity(0.06)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Lays chips in rows, 6 apart.
private struct ChipFlow: Layout {
    var gap: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? AlborCustomizeMetrics.inner
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += row + gap; row = 0 }
            x += size.width + gap; row = max(row, size.height)
        }
        return CGSize(width: width, height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += row + gap; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + gap; row = max(row, size.height)
        }
    }
}

// MARK: - Page

private struct AlborCustomizePage: View {
    @AppStorage(AlborNewTabKeys.background) private var background = AlborNewTabBackground.colour.rawValue
    @AppStorage(AlborNewTabKeys.greeting) private var showGreeting = true
    @AppStorage(AlborNewTabKeys.shortcuts) private var showShortcuts = false   // Albor (owner, 19 Dec 2026): a fresh new tab is the field and the clock; the rest is opt-in from Customize.
    @AppStorage(AlborNewTabKeys.note) private var showNote = false
    @AppStorage(AlborNewTabKeys.watermark) private var showWatermark = true
    @AppStorage(AlborNewTabKeys.photoVersion) private var photoVersion = 0
    @Environment(\.alborSpaceTint) private var tint
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: AlborCustomizeMetrics.section) {
            VStack(alignment: .leading, spacing: AlborCustomizeMetrics.labelGap) {
                partLabel("Background")
                HStack(alignment: .top, spacing: AlborCustomizeMetrics.pictureGap) {
                    ForEach([AlborNewTabBackground.colour, .photo, .paper, .plain], id: \.self) { mode in
                        PictureChoice(title: mode.title, selected: background == mode.rawValue, action: { choose(mode) }) { thumb(mode) }
                    }
                }
                if background == AlborNewTabBackground.photo.rawValue {
                    Button("Choose Another Photo…", action: choosePhoto)
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                }
            }
            VStack(alignment: .leading, spacing: AlborCustomizeMetrics.labelGap) {
                partLabel("Show")
                ChipFlow {
                    ShowChip(title: "Greeting", on: $showGreeting)
                    ShowChip(title: "Favourites", on: $showShortcuts)
                    ShowChip(title: "Space note", on: $showNote)
                    ShowChip(title: "Corner mark", on: $showWatermark)
                }
                if showGreeting {
                    Text("Click the greeting on the page to add your name.")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var surface: Color { scheme == .dark ? NookDesign.Surface.raised : AlborNewTab.paperLight }

    @ViewBuilder
    private func thumb(_ mode: AlborNewTabBackground) -> some View {
        switch mode {
        case .colour:
            surface.overlay(LinearGradient(colors: [(tint ?? AlborNewTab.gold).opacity(0.45), .clear], startPoint: .top, endPoint: .bottom))
        case .photo:
            if let image = NSImage(contentsOf: AlborNewTabKeys.photoURL) {
                Image(nsImage: image).resizable().scaledToFill().id(photoVersion)
            } else {
                LinearGradient(stops: [.init(color: Color(red: 0.62, green: 0.71, blue: 0.79), location: 0), .init(color: Color(red: 0.8, green: 0.83, blue: 0.84), location: 0.45),
                                       .init(color: Color(red: 0.56, green: 0.61, blue: 0.49), location: 0.46), .init(color: Color(red: 0.25, green: 0.29, blue: 0.2), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        case .paper:
            surface.overlay(Image("AlborPaper").resizable(resizingMode: .tile).opacity(scheme == .dark ? 0.3 : 0.6))
        case .plain:
            surface
        }
    }

    private func choose(_ mode: AlborNewTabBackground) {
        if mode == .photo && NSImage(contentsOf: AlborNewTabKeys.photoURL) == nil {
            choosePhoto()
            guard NSImage(contentsOf: AlborNewTabKeys.photoURL) != nil else { return }
        }
        background = mode.rawValue
    }

    private func choosePhoto() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let dest = AlborNewTabKeys.photoURL
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            photoVersion += 1
            background = AlborNewTabBackground.photo.rawValue
        } catch {
            NSSound.beep()
        }
    }
}

// MARK: - Widgets

/// Drawings of the three layouts for the Layout choice.
private enum LayoutSketch {
    static func line(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat = 0.07, strong: Bool = false) -> some View {
        GeometryReader { g in
            Capsule().fill(Color.primary.opacity(strong ? 0.55 : 0.28))
                .frame(width: g.size.width * w, height: max(2, g.size.height * h))
                .position(x: g.size.width * (x + w / 2), y: g.size.height * (y + h / 2))
        }
    }
    static func field(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) -> some View {
        GeometryReader { g in
            RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.8))
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.black.opacity(0.14), lineWidth: 0.5))
                .frame(width: g.size.width * w, height: g.size.height * 0.13)
                .position(x: g.size.width * (x + w / 2), y: g.size.height * (y + 0.065))
        }
    }
}

private struct AlborCustomizeWidgets: View {
    @AppStorage(AlborWidgetKeys.layout) private var layout = AlborNewTabLayout.quiet.rawValue
    // Read so the gallery redraws when a widget is turned on or off.
    @AppStorage(AlborWidgetKeys.weather) private var w1 = false
    @AppStorage(AlborWidgetKeys.today) private var w2 = false
    @AppStorage(AlborWidgetKeys.focus) private var w3 = false
    @AppStorage(AlborWidgetKeys.countdown) private var w4 = false
    @AppStorage(AlborWidgetKeys.reading) private var w5 = false
    @Environment(\.alborSpaceTint) private var tint

    private var onCount: Int { [w1, w2, w3, w4, w5].filter { $0 }.count }
    private var chosen: AlborNewTabLayout { AlborNewTabLayout.from(layout) }

    var body: some View {
        VStack(alignment: .leading, spacing: AlborCustomizeMetrics.section) {
            VStack(alignment: .leading, spacing: AlborCustomizeMetrics.labelGap) {
                partLabel("Layout")
                HStack(alignment: .top, spacing: AlborCustomizeMetrics.pictureGap) {
                    PictureChoice(title: AlborNewTabLayout.quiet.title, selected: chosen == .quiet, action: { layout = AlborNewTabLayout.quiet.rawValue }) {
                        ZStack {
                            backdrop
                            LayoutSketch.line(0.07, 0.1, 0.2, 0.1, strong: true)
                            LayoutSketch.line(0.75, 0.1, 0.18)
                            LayoutSketch.field(0.24, 0.42, 0.52)
                            LayoutSketch.line(0.07, 0.8, 0.18)
                            LayoutSketch.line(0.75, 0.8, 0.18)
                        }
                    }
                    PictureChoice(title: AlborNewTabLayout.columns.title, selected: chosen == .columns, action: { layout = AlborNewTabLayout.columns.rawValue }) {
                        ZStack {
                            backdrop
                            LayoutSketch.line(0.09, 0.2, 0.3, 0.1, strong: true)
                            LayoutSketch.field(0.09, 0.42, 0.44)
                            LayoutSketch.line(0.66, 0.2, 0.25)
                            LayoutSketch.line(0.66, 0.44, 0.25)
                            LayoutSketch.line(0.66, 0.68, 0.25)
                        }
                    }
                    PictureChoice(title: AlborNewTabLayout.lock.title, selected: chosen == .lock, action: { layout = AlborNewTabLayout.lock.rawValue }) {
                        ZStack {
                            backdrop
                            LayoutSketch.line(0.36, 0.1, 0.28, 0.14, strong: true)
                            LayoutSketch.field(0.24, 0.36, 0.52)
                            LayoutSketch.line(0.14, 0.68, 0.18)
                            LayoutSketch.line(0.41, 0.68, 0.18)
                            LayoutSketch.line(0.68, 0.68, 0.18)
                        }
                    }
                }
                Text("Drag a widget onto another on the page to swap them.")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: AlborCustomizeMetrics.labelGap) {
                partLabel("Widgets", trailing: onCount > 0 ? "\(onCount) on" : nil)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: AlborCustomizeMetrics.galleryGap, alignment: .top),
                                    GridItem(.flexible(), alignment: .top)],
                          alignment: .leading, spacing: AlborCustomizeMetrics.galleryRowGap) {
                    ForEach(AlborPaperWidget.allCases, id: \.self) { PaperTile(widget: $0) }
                }
                .id(onCount)
            }
        }
    }

    private var backdrop: some View {
        LinearGradient(colors: [(tint ?? AlborNewTab.gold).opacity(0.4), Color(nsColor: .windowBackgroundColor)], startPoint: .top, endPoint: .bottom)
    }
}

/// One widget in the gallery, drawn as on the page at half size, with a + or ✓ badge.
private struct PaperTile: View {
    let widget: AlborPaperWidget
    @Environment(\.alborSpaceTint) private var tint

    static let scale: CGFloat = 0.5
    static let inset: CGFloat = 8
    /// Two columns 10 apart in the panel's 268: 129 each; 8 inside on every side.
    static var inner: CGSize {
        CGSize(width: (AlborCustomizeMetrics.inner - AlborCustomizeMetrics.galleryGap) / 2 - inset * 2, height: 48)
    }

    var body: some View {
        let d = UserDefaults.standard
        let on = d.bool(forKey: widget.enabledKey)
        let accent = tint.map { NookDesign.Surface.readable($0, minimum: 3) } ?? .accentColor
        let shape = RoundedRectangle(cornerRadius: AlborCustomizeMetrics.pictureRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 4) {
            Button { d.set(!on, forKey: widget.enabledKey) } label: {
                // Drawn at full size in a box twice the tile's inside, then halved: scaleEffect alone
                // leaves the layout at full size, which made the tiles overflow (0.4.14).
                widget.view(align: .leading, week: false, open: { _ in })
                    .frame(width: Self.inner.width / Self.scale, height: Self.inner.height / Self.scale, alignment: .topLeading)
                    .scaleEffect(Self.scale, anchor: .topLeading)
                    .frame(width: Self.inner.width, height: Self.inner.height, alignment: .topLeading)
                    .clipped()
                    .padding(Self.inset)
                    .allowsHitTesting(false)
                    .opacity(on ? 1 : 0.5)
                    .background(shape.fill(Color.primary.opacity(0.04)))
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                    .overlay(alignment: .topTrailing) {
                        AlborIcon(on ? .check : .plus, size: 10)
                            .foregroundStyle(on ? .white : .secondary)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(on ? AnyShapeStyle(accent) : AnyShapeStyle(.background)))
                            .overlay(Circle().strokeBorder(on ? .clear : Color.primary.opacity(0.18), lineWidth: 0.5))
                            .padding(4)
                    }
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .help(on ? "Remove \(title)" : "Add \(title)")
            Text(title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
        }
    }

    private var title: String {
        switch widget {
        case .weather: "Weather"
        case .focus: "Focus"
        case .next: "Next meeting"
        case .countdown: "Countdown"
        case .reading: "Continue reading"
        }
    }
}

// MARK: - Browsing

private struct AlborCustomizeBrowsing: View {
    @AppStorage(AlborFocusKeys.toolbar) private var timer = true
    @AppStorage(AlborWidgetKeys.chipMeeting) private var meeting = true
    @AppStorage(AlborWidgetKeys.chipRain) private var rain = true
    @AppStorage(AlborWidgetKeys.chipCountdown) private var countdown = true

    var body: some View {
        VStack(alignment: .leading, spacing: AlborCustomizeMetrics.labelGap) {
            partLabel("While browsing")
            VStack(alignment: .leading, spacing: 10) {
                row(AlborLucide.timer, "Focus timer in the toolbar", "While a session runs", $timer)
                row(AlborLucide.calendar, "Next meeting", "15 minutes before, with Join", $meeting)
                row(AlborLucide.umbrella, "Rain coming", "When rain starts within the hour", $rain)
                row(AlborLucide.flag, "Countdown day", "On the day itself", $countdown)
            }
            Divider().padding(.top, 4)
            Text("Glow, sound and quiet sites are in the timer: click it in the toolbar.")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ icon: [String], _ title: String, _ sub: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            AlborLucideGlyph(icon, size: 13)
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.07)))
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(sub).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: on).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
    }
}

// MARK: - Settings on the page

/// Weather's city, set by clicking the weather widget.
struct AlborWeatherCityEditor: View {
    /// Opens Open-Meteo's page in an Albor tab.
    let open: (URL) -> Void
    @AppStorage(AlborWidgetKeys.city) private var city = ""
    @AppStorage(AlborWidgetKeys.useLocation) private var useLocation = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Weather").font(NookDesign.Font.label)
            TextField("City, like Amsterdam", text: $city)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .nookControlSurface(in: NookDesign.Radius.shape(10))
                .onSubmit { dismiss() }
                .disabled(useLocation)
                .opacity(useLocation ? 0.45 : 1)
            HStack {
                Text("Use my location").font(.system(size: 13, weight: .medium))
                Spacer(minLength: 8)
                Toggle("Use my location", isOn: $useLocation).labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            .frame(height: 28)
            .onChange(of: useLocation) { _, on in if on { AlborLocation.shared.ask() } }
            if useLocation && AlborLocation.shared.refused {
                Text("Location is off for Albor in System Settings.")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open System Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(NookDesign.Radius.shape(10).fill(NookDesign.Surface.fillPressed))
            } else {
                (useLocation ? Text("Your rough location goes to \(Self.credit) for the weather, and to Apple for the town's name.")
                             : Text("From \(Self.credit). Only the city's name leaves your Mac."))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    .tint(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.openURL, OpenURLAction { url in
                        dismiss()
                        open(url)
                        return .handled
                    })
            }
        }
        .padding(16)
        .frame(width: 260)
    }

    /// Open-Meteo's licence asks for a link to them by their data: underlined, in the text's own grey.
    private static let credit: AttributedString = {
        var name = AttributedString("Open-Meteo")
        name.link = URL(string: "https://open-meteo.com/")
        name.underlineStyle = .single
        return name
    }()
}

/// The countdown's name and date, set by clicking the countdown widget.
struct AlborCountdownEditor: View {
    @AppStorage(AlborWidgetKeys.countdownTitle) private var title = "Holiday"
    @AppStorage(AlborWidgetKeys.countdownDate) private var date = Date().timeIntervalSince1970

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Countdown").font(NookDesign.Font.label)
            TextField("What it's for", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .nookControlSurface(in: NookDesign.Radius.shape(10))
            DatePicker("Date", selection: Binding(get: { Date(timeIntervalSince1970: date) }, set: { date = $0.timeIntervalSince1970 }),
                       in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
        }
        .padding(16)
        .frame(width: 260)
    }
}

/// Your name for the greeting, set by clicking the greeting.
struct AlborGreetingNameEditor: View {
    @AppStorage(AlborNewTabKeys.name) private var name = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your name").font(NookDesign.Font.label)
            TextField("Optional", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .nookControlSurface(in: NookDesign.Radius.shape(10))
                .onSubmit { dismiss() }
        }
        .padding(16)
        .frame(width: 240)
    }
}

#if DEBUG
/// DEBUG: the three tabs side by side, light and dark, into the snapshot folder (customize-tabs.png).
/// Popovers don't reach snapshots and AppKit controls (the segmented picker, switches) don't draw in
/// ImageRenderer, so this checks layout and spacing only.
@MainActor
enum AlborCustomizeSnapshot {
    static func write(tint: Color?) {
        func column(_ scheme: ColorScheme) -> some View {
            HStack(alignment: .top, spacing: 24) {
                AlborCustomizePage().frame(width: AlborCustomizeMetrics.inner, alignment: .leading)
                AlborCustomizeWidgets().frame(width: AlborCustomizeMetrics.inner, alignment: .leading)
                AlborCustomizeBrowsing().frame(width: AlborCustomizeMetrics.inner, alignment: .leading)
            }
            .padding(AlborCustomizeMetrics.padding)
            .background(scheme == .dark ? Color(white: 0.17) : Color(white: 0.97))
            .environment(\.colorScheme, scheme)
            .environment(\.alborSpaceTint, tint)
        }
        let sheet = VStack(alignment: .leading, spacing: 0) { column(.light); column(.dark) }
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
        if let cg = renderer.cgImage {
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir + "/customize-tabs.png"))
        }
    }
}
#endif
