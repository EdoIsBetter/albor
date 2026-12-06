// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFocusViews.swift
//  Albor
//
//  The focus timer's views: its ring, the toolbar timer and the popover behind it.
//  The popover is built like the site popover (ExtensionLibraryView), owner's reference for "native":
//  300 wide, padding 12, the 44 action tiles, a Settings list of round-icon rows with their state
//  written under them, a hairline, then a footer pill and a "…" circle. Its tile and row styles are
//  copies of that file's private ActionTileStyle, ActionTileLabel and SiteSettingRow.
//

import NookDesign
import NookUI
import SwiftUI

// MARK: - Colours

/// The timer's colours follow the space (owner, 6 Dec 2026): focus is the space colour, a break the
/// same colour lifted towards white. Without a space colour (a private window) they fall back to the
/// sun from the weather icons (coral to gold) and the icon blue.
@MainActor
enum AlborFocusColor {
    private static let sunCoral = Color(red: 236 / 255, green: 116 / 255, blue: 70 / 255)
    private static let sunGold = Color(red: 244 / 255, green: 176 / 255, blue: 75 / 255)
    private static let iconBlue = Color(red: 76 / 255, green: 155 / 255, blue: 239 / 255)

    /// Focus.
    static var coral: Color { AlborAccent.shared.color ?? sunCoral }
    /// The light end of focus.
    static var gold: Color { AlborAccent.shared.color.map { AlborAccent.lighter($0, by: 0.25) } ?? sunGold }
    static var warm: LinearGradient { LinearGradient(colors: [coral, gold], startPoint: .topLeading, endPoint: .bottomTrailing) }
    /// A break.
    static var blue: Color { AlborAccent.shared.color.map { AlborAccent.lighter($0, by: 0.5) } ?? iconBlue }
}

// MARK: - Ring

/// A ring that drains clockwise from the top: the space colour for focus, a lighter shade of it for a
/// break, grey when paused.
struct AlborFocusRing: View {
    var fraction: Double
    var isBreak = false
    var isPaused = false
    var lineWidth: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(style, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .animation(.linear(duration: 0.25), value: fraction)
    }

    private var style: AnyShapeStyle {
        if isPaused { return AnyShapeStyle(Color.primary.opacity(0.3)) }
        if isBreak { return AnyShapeStyle(AlborFocusColor.blue) }
        return AnyShapeStyle(AlborFocusColor.warm)
    }
}

// MARK: - Toolbar timer

/// The timer in the toolbar: plain like the bar's other tools (no box until hovered), an 18 ring and
/// the time. Only there while a session runs. Glows when a phase has ended and waits for a click.
struct AlborFocusChip: View {
    var height: CGFloat = 28
    @AppStorage(AlborFocusKeys.toolbar) private var showInToolbar = true
    @State private var open = false
    @State private var glow = false

    var body: some View {
        let focus = AlborFocus.shared
        if focus.isActive && showInToolbar {
            Button { open.toggle() } label: {
                HStack(spacing: NookDesign.Spacing.sm) {
                    AlborFocusRing(fraction: focus.isWaiting ? 0 : focus.fraction, isBreak: focus.phase.isBreak,
                                   isPaused: focus.isPaused && !focus.isWaiting)
                        .frame(width: 18, height: 18)
                    if focus.isWaiting {
                        Text(focus.phase.isBreak ? "Break" : "Focus").font(NookDesign.Font.secondary.weight(.semibold))
                    } else {
                        if focus.phase.isBreak {
                            Text("Break").font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                        }
                        Text(focus.timeLabel)
                            .font(NookDesign.Font.secondary.weight(.semibold).monospacedDigit())
                            .foregroundStyle(focus.isPaused ? .secondary : .primary)
                        if focus.isPaused {
                            Image(systemName: "pause.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.leading, 5)
                .padding(.trailing, 8)
                .frame(height: height)
            }
            .buttonStyle(AlborFocusChipStyle(on: open, glowing: focus.isWaiting && glow))
            .popover(isPresented: $open, arrowEdge: .bottom) { AlborFocusPopover() }
            .alborHelp(focus.isWaiting ? "\(focus.phaseTitle) is ready" : "\(focus.phaseTitle) · \(focus.timeLabel) left")
            .onChange(of: focus.isWaiting, initial: true) { _, waiting in
                // Breathes until clicked; still under Reduce Motion.
                guard waiting, !NookDesign.Motion.isReduced else { glow = waiting; return }
                withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { glow = true }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }
}

/// NookIconButtonStyleAlbor's look at any width: a fill on hover, raised while its popover is open.
struct AlborFocusChipStyle: ButtonStyle {
    var on = false
    var glowing = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = NookDesign.Radius.shape(12)
        configuration.label
            .background {
                if on {
                    shape.fill(NookDesign.Surface.raised)
                        .overlay(shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
                        .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                } else if configuration.isPressed {
                    shape.fill(NookDesign.Surface.fillPressed)
                } else if hovering {
                    shape.fill(NookDesign.Surface.fill)
                }
            }
            .overlay {
                shape.strokeBorder(AlborFocusColor.coral.opacity(glowing ? 0.6 : 0), lineWidth: 1)
                    .shadow(color: AlborFocusColor.coral.opacity(glowing ? 0.45 : 0), radius: 7)
            }
            .contentShape(shape)
            .onHover { hovering = $0 }
    }
}

// MARK: - Popover

struct AlborFocusPopover: View {
    @AppStorage(AlborFocusKeys.autoStart) private var autoStart = true
    @AppStorage(AlborFocusKeys.quiet) private var quiet = true
    @AppStorage(AlborFocusKeys.glow) private var glow = AlborFocusGlowMode.screen.rawValue
    @AppStorage(AlborFocusKeys.sound) private var sound = true
    @State private var editingQuiet = false

    private let width: CGFloat = 300
    private let columns = Array(repeating: GridItem(.flexible(), spacing: NookDesign.Spacing.sm), count: 4)

    var body: some View {
        let focus = AlborFocus.shared
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            HStack(spacing: NookDesign.Spacing.lg) {
                AlborFocusRing(fraction: focus.isWaiting ? 1 : focus.fraction, isBreak: focus.phase.isBreak,
                               isPaused: focus.isPaused && !focus.isWaiting, lineWidth: 5)
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(focus.timeLabel)
                        .font(.system(size: 40, weight: .light, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                    Text("\(focus.phaseTitle) · \(focus.detail)")
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            LazyVGrid(columns: columns, spacing: NookDesign.Spacing.sm) {
                Button { focus.reset() } label: { AlborActionTileLabel(systemImage: "arrow.counterclockwise") }
                    .buttonStyle(AlborActionTileStyle()).alborHelp("Start this one again")
                Button { focus.toggle() } label: { AlborActionTileLabel(systemImage: focus.isPaused ? "play.fill" : "pause.fill") }
                    .buttonStyle(AlborActionTileStyle()).alborHelp(focus.isWaiting ? "Start \(focus.phaseTitle.lowercased())" : focus.isPaused ? "Resume" : "Pause")
                Button { focus.skip() } label: { AlborActionTileLabel(systemImage: "forward.end") }
                    .buttonStyle(AlborActionTileStyle()).alborHelp(focus.phase.isBreak ? "Skip the break" : "Skip to the break")
                Button { focus.isFloating.toggle() } label: { AlborActionTileLabel(systemImage: focus.isFloating ? "pip.exit" : "pip.enter") }
                    .buttonStyle(AlborActionTileStyle()).alborHelp(focus.isFloating ? "Stop floating" : "Float the timer above every app")
            }

            VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
                Text("Settings")
                    .font(NookDesign.Font.title)
                    .padding(.bottom, NookDesign.Spacing.xxs)
                AlborSettingRow(icon: "repeat", title: "Start the next one by itself", subtitle: autoStart ? "On" : "Off", isOn: autoStart) {
                    autoStart.toggle()
                }
                AlborSettingRow(icon: "moon.fill", title: "Quiet sites",
                                subtitle: quiet ? "On · \(AlborFocus.shared.quietHosts.count) sites" : "Off", isOn: quiet) {
                    quiet.toggle()
                    AlborFocus.shared.updateGate()
                }
                let mode = AlborFocusGlowMode(rawValue: glow) ?? .screen
                AlborSettingRow(icon: "sun.max.fill", title: "Glow at the end", subtitle: mode.title, isOn: mode != .off) {
                    let all = AlborFocusGlowMode.allCases
                    glow = all[(all.firstIndex(of: mode)! + 1) % all.count].rawValue
                }
                AlborSettingRow(icon: sound ? "bell.fill" : "bell.slash.fill", title: "Sound and notification", subtitle: sound ? "On" : "Off", isOn: sound) {
                    sound.toggle()
                }
            }

            Rectangle().fill(NookDesign.Surface.hairline).frame(height: 1)

            HStack {
                Button { focus.stop() } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(NookDesign.Font.body)
                        .padding(.horizontal, NookDesign.Spacing.md)
                        .frame(height: NookDesign.Size.row)
                        .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.md))
                        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
                }
                .buttonStyle(.plain)
                .alborHelp("End the session")

                Spacer()

                Menu {
                    Button("Edit Quiet Sites…") { editingQuiet = true }
                    Divider()
                    Button("Start Over at Session 1") { focus.stop(); focus.start() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: NookDesign.Size.spaceIcon, weight: .semibold))
                        .frame(width: NookDesign.Size.iconButton + NookDesign.Spacing.xs,
                               height: NookDesign.Size.iconButton + NookDesign.Spacing.xs)
                        .background(NookDesign.Surface.fillPressed, in: Circle())
                        .contentShape(Circle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .fixedSize()
                .alborHelp("More")
            }
        }
        .padding(NookDesign.Spacing.lg)
        .frame(width: width)
        .sheet(isPresented: $editingQuiet) { AlborQuietSitesEditor() }
    }
}

/// Quiet sites, one per line.
struct AlborQuietSitesEditor: View {
    @AppStorage(AlborFocusKeys.quietList) private var list = AlborFocusKeys.defaultQuietList
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quiet sites").font(.system(size: 15, weight: .semibold))
            Text("During a focus session these show a calm page first. One site per line.")
                .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
            TextEditor(text: $list)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 160)
                .nookControlSurface(in: NookDesign.Radius.shape(10))
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(16)
        .frame(width: 320)
    }
}

// MARK: - Copies of the site popover's private styles (ExtensionLibraryView)

/// Arc's square action tile: a raised dark key with a soft top light, pressing in a touch.
struct AlborActionTileStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .background {
                NookDesign.Radius.shape(NookDesign.Radius.lg)
                    .fill(configuration.isPressed ? NookDesign.Surface.fillPressed
                          : isHovering && isEnabled ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill)
                    .overlay(alignment: .top) {
                        NookDesign.Radius.shape(NookDesign.Radius.lg)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.12), .clear], startPoint: .top, endPoint: .center))
                    }
            }
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
            .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
            .onHoverTracking { isHovering = $0 }
    }
}

struct AlborActionTileLabel: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: NookDesign.Size.spaceIcon + 4, weight: .regular))
            .contentTransition(.symbolEffect(.replace))
            .frame(maxWidth: .infinity)
            .frame(height: NookDesign.Size.essentialsTile)
    }
}

struct AlborSettingRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let isOn: Bool
    let action: () -> Void

    @State private var isHovering = false
    private let iconSize: CGFloat = 32

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: NookDesign.Size.spaceIcon, weight: .semibold))
                .foregroundStyle(isOn ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                .frame(width: iconSize, height: iconSize)
                .background(isOn ? Color.primary : Color.primary.opacity(0.16), in: Circle())
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(NookDesign.Font.label)
                    .lineLimit(1)
                Text(subtitle)
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NookDesign.Spacing.xs)
        .padding(.vertical, NookDesign.Spacing.xs)
        .background(isHovering ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.md))
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        .onHoverTracking { isHovering = $0 }
        .onTapGesture { withAnimation(NookDesign.Motion.quick) { action() } }
        .animation(NookDesign.Motion.quick, value: isOn)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
