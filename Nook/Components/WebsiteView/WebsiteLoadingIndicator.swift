// Licensed under GPL-3.0. See LICENSE.
//
//  WebsiteLoadingIndicator.swift
//  Nook
//
//  Created by Maciek Bagiński on 31/07/2025.
//
//  Albor (owner, 4 Dec 2026: "it must have a climax"): dawn breaks, a light on the card's top edge
//  that fades out towards the corners. It grows out from the
//  centre with the page's real progress, slowing as it nears the end and never reaching the
//  edges early, its glow building as it goes; near the end it breathes, waiting. When the page
//  finishes it holds its breath (draws in, dims), bursts to both edges and peaks with a swell and
//  flash, then thins and fades where it is instead of shrinking back. A failed load just fades.
//

import SwiftUI
import WebKit
import NookDesign
import NookWeb
import NookSettings

struct WebsiteLoadingIndicator: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.alborSpaceTint) private var spaceTint   // Albor: the light in the space colour
    /// Albor: Settings › Appearance › Loading line. Off keeps the strip, so nothing moves.
    @AppStorage(AlborPrefs.Key.showLoadingLine) private var showLine = true
    @StateObject private var line = DawnLine()

    /// Albor (owner, 12 Dec 2026): the space colour, lightened or darkened only as far as it
    /// needs to show against the chrome (black and very pale spaces vanished). Gold stays gold.
    private var lineColor: Color {
        spaceTint.map { NookDesign.Surface.readable($0, minimum: 3) } ?? NookDesign.Surface.dawn
    }

    private var session: PageSession? { browserManager.tabs.selectedSession(in: windowState) }

    var body: some View {
        GeometryReader { geo in
          // Suspense: past 70% the light breathes while it waits for the page.
          let pulsing = showLine && line.breathing && line.opacity > 0
          let tint = lineColor
          TimelineView(.animation(paused: !pulsing)) { timeline in
            let pulse = pulsing
                ? 0.5 + 0.5 * sin(timeline.date.timeIntervalSinceReferenceDate * 2 * .pi / 1.1) : 0
            // Albor (owner's reference): a light on the card's top edge, gold in the middle and
            // fading out towards the corners.
            DawnLens()
                .fill(LinearGradient(stops: [
                    .init(color: tint.opacity(0.15), location: 0),
                    .init(color: tint, location: 0.12),
                    .init(color: tint, location: 0.88),
                    .init(color: tint.opacity(0.15), location: 1),
                ], startPoint: .leading, endPoint: .trailing))
                .frame(width: geo.size.width * line.fraction, height: line.thickness)
                // The glow builds with the page's progress, flashes at the peak, dims for the held breath.
                .brightness(line.glow ? 0.25 : line.held ? -0.12 : 0.08 * line.charge + 0.06 * pulse)
                .shadow(color: tint.opacity(line.glow ? 1 : line.held ? 0.2 : 0.3 + 0.35 * line.charge + 0.25 * pulse),
                        radius: line.glow ? 10 : 2 + 3 * line.charge + 2 * pulse)
                .opacity(showLine ? line.opacity : 0)
                // Centred, so it grows both ways, and on the strip's bottom: the card's top edge.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .offset(y: line.thickness / 2)
          }
        }
        .frame(maxWidth: .infinity)
        .frame(height: AlborLayout.toolbarTop)  // Albor: the strip above the toolbar (plan §2b)
        .allowsHitTesting(false)
        .onAppear {
            line.reduceMotion = reduceMotion
            line.failed = { [weak browserManager, windowState] in
                switch browserManager?.tabs.selectedSession(in: windowState)?.loadingState {
                case .didFail, .didFailProvisionalNavigation: return true
                default: return false
                }
            }
            line.attach(session?.webView)
        }
        .onChange(of: session?.webView) { _, webView in line.attach(webView) }
        .onChange(of: reduceMotion) { _, value in line.reduceMotion = value }
    }
}

/// A lens: full thickness in the middle, thinning to fine points at both ends, so the light
/// reads as spreading out from the centre.
private struct DawnLens: Shape {
    /// Share of the width at each end over which it thins to a point.
    var taper: CGFloat = 0.22

    func path(in rect: CGRect) -> Path {
        let w = rect.width, mid = rect.midY, half = rect.height / 2
        let t = w * taper
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: mid))
        path.addCurve(to: CGPoint(x: rect.minX + t, y: mid - half),
                      control1: CGPoint(x: rect.minX + t * 0.35, y: mid - half * 0.55),
                      control2: CGPoint(x: rect.minX + t * 0.6, y: mid - half))
        path.addLine(to: CGPoint(x: rect.maxX - t, y: mid - half))
        path.addCurve(to: CGPoint(x: rect.maxX, y: mid),
                      control1: CGPoint(x: rect.maxX - t * 0.6, y: mid - half),
                      control2: CGPoint(x: rect.maxX - t * 0.35, y: mid - half * 0.55))
        path.addCurve(to: CGPoint(x: rect.maxX - t, y: mid + half),
                      control1: CGPoint(x: rect.maxX - t * 0.35, y: mid + half * 0.55),
                      control2: CGPoint(x: rect.maxX - t * 0.6, y: mid + half))
        path.addLine(to: CGPoint(x: rect.minX + t, y: mid + half))
        path.addCurve(to: CGPoint(x: rect.minX, y: mid),
                      control1: CGPoint(x: rect.minX + t * 0.6, y: mid + half),
                      control2: CGPoint(x: rect.minX + t * 0.35, y: mid + half * 0.55))
        path.closeSubpath()
        return path
    }
}

/// The line's state, driven by the web view's `estimatedProgress` and `isLoading`.
@MainActor
private final class DawnLine: ObservableObject {
    /// Share of the strip's width, 0…1.
    @Published private(set) var fraction: CGFloat = 0
    @Published private(set) var opacity: Double = 0
    @Published private(set) var glow = false
    /// The lens's thickness at its middle: 2.25 while loading, 3.5 at the peak, thinning as it fades.
    @Published private(set) var thickness: CGFloat = DawnLine.resting
    /// How far the page has loaded, 0…1: the glow builds with it.
    @Published private(set) var charge: Double = 0
    /// Near the end of a load: the light breathes, waiting.
    @Published private(set) var breathing = false
    /// The held breath just before the climax: drawn in and dimmed.
    @Published private(set) var held = false
    var reduceMotion = false
    /// Whether the tab's last load failed, read when loading stops.
    var failed: () -> Bool = { false }

    /// While loading the line stays inside this share, so the finish always has somewhere to go.
    private static let loadingCeiling: CGFloat = 0.86
    private static let growth = Animation.spring(response: 0.55, dampingFraction: 1)
    private static let resting: CGFloat = 2.25
    private static let peak: CGFloat = 3.5
    /// The held breath: a short draw-in before the burst.
    private static let anticipation = Animation.easeOut(duration: 0.13)
    /// The burst: speeds up all the way to the edges, so the arrival lands hard.
    private static let rush = Animation.timingCurve(0.6, 0, 0.9, 0.55, duration: 0.3)
    /// Release: the light thins and dissipates, quickly at first, then lingering.
    private static let release = Animation.timingCurve(0.2, 0.7, 0.3, 1, duration: 0.6)

    private weak var webView: WKWebView?
    private var progressObservation: NSKeyValueObservation?
    private var loadingObservation: NSKeyValueObservation?
    private var finish: Task<Void, Never>?

    func attach(_ webView: WKWebView?) {
        guard webView !== self.webView else { return }
        progressObservation?.invalidate()
        loadingObservation?.invalidate()
        finish?.cancel()
        self.webView = webView
        // Another tab: show where it is, without animating from the last one.
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            glow = false
            held = false
            thickness = Self.resting
            if let webView, webView.isLoading {
                fraction = Self.share(for: webView.estimatedProgress)
                charge = webView.estimatedProgress
                breathing = charge >= 0.7
                opacity = 1
            } else {
                fraction = 0
                charge = 0
                breathing = false
                opacity = 0
            }
        }
        guard let webView else { return }
        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
            MainActor.assumeIsolated { self?.progressed(view) }
        }
        loadingObservation = webView.observe(\.isLoading, options: [.new]) { [weak self] view, _ in
            MainActor.assumeIsolated { self?.loadingChanged(view) }
        }
    }

    /// Eased so the line moves quickly at first and slows towards the ceiling.
    private static func share(for progress: Double) -> CGFloat {
        let p = min(max(progress, 0), 1)
        return 0.06 + (loadingCeiling - 0.06) * CGFloat(1 - pow(1 - p, 2))
    }

    private func progressed(_ view: WKWebView) {
        guard view.isLoading, finish == nil else { return }
        let target = Self.share(for: view.estimatedProgress)
        guard target > fraction else { return }   // never backwards
        withAnimation(Self.growth) {
            fraction = target
            charge = view.estimatedProgress
            opacity = 1
        }
        if view.estimatedProgress >= 0.7 { breathing = true }
    }

    private func loadingChanged(_ view: WKWebView) {
        if view.isLoading {
            // A new load: start again from the centre.
            finish?.cancel()
            finish = nil
            var start = Transaction()
            start.disablesAnimations = true
            withTransaction(start) {
                glow = false
                held = false
                breathing = false
                charge = 0
                thickness = Self.resting
                fraction = 0
                opacity = 1
            }
            progressed(view)
        } else if opacity > 0 {
            // The navigation delegate may report a failure just after isLoading drops.
            DispatchQueue.main.async { [weak self] in
                guard let self, !view.isLoading else { return }
                self.complete(succeeded: !self.failed())
            }
        }
    }

    /// The climax: tension to both edges, a peak (swell, flash, glow) right on arrival, then release.
    private func complete(succeeded: Bool) {
        finish?.cancel()
        finish = Task { [weak self] in
            guard let self else { return }
            breathing = false
            if succeeded && !reduceMotion {
                // The held breath: drawn in a little and dimmed.
                withAnimation(Self.anticipation) {
                    fraction *= 0.94
                    thickness = 1.75
                    held = true
                }
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled else { return }
                // The burst to both edges; the swell and flash peak right on arrival.
                withAnimation(Self.rush) {
                    fraction = 1
                    held = false
                }
                try? await Task.sleep(for: .milliseconds(170))
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.13)) {
                    thickness = Self.peak
                    glow = true
                }
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { return }
            }
            withAnimation(Self.release) {
                opacity = 0
                glow = false
                held = false
                thickness = 0.75
            }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                fraction = 0
                charge = 0
                thickness = Self.resting
            }
            finish = nil
        }
    }

    deinit {
        progressObservation?.invalidate()
        loadingObservation?.invalidate()
        finish?.cancel()
    }
}
