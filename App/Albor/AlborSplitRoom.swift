// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSplitRoom.swift
//  Albor
//
//  A tab dragged over the page (owner, 26 Dec 2026, after Dia): no cards to aim at. The page, or every
//  pane of a split, moves over and leaves the tab's place free at the side it is nearer to, at the size
//  it will have. Dropped, the tab fills that place and nothing else moves; dragged away, it closes.
//

import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

struct AlborSplitRoom: Equatable {
    var side: SplitViewManager.Side
    /// The tab's place and the gap beside it.
    var width: CGFloat

    /// Nearer to which side; past the middle by a little before it changes its mind.
    static func side(at x: CGFloat, in width: CGFloat, now: SplitViewManager.Side?) -> SplitViewManager.Side {
        let middle = width / 2, slack: CGFloat = 24
        switch now {
        case .left: return x > middle + slack ? .right : .left
        case .right: return x < middle - slack ? .left : .right
        case nil: return x < middle ? .left : .right
        }
    }
}

extension View {
    /// Clears the place kept free for a dragged tab. For each part of the card on its own: the row above a
    /// split stays as it is.
    func alborSplitRoom(_ window: UUID) -> some View { modifier(AlborSplitRoomPadding(window: window)) }

    /// Takes tabs dropped anywhere on it, and shows the place kept free under it.
    func alborTakesTabs(browser: BrowserManager, window: BrowserWindowState, top: CGFloat, inset: CGFloat, radius: CGFloat, enabled: Bool) -> some View {
        background { if enabled { AlborSplitRoomPlace(window: window.id, top: top, inset: inset, radius: radius) } }
            .overlay { if enabled { AlborSplitDropArea(browser: browser, window: window.id, inset: inset).allowsHitTesting(false).accessibilityHidden(true) } }
    }
}

private struct AlborSplitRoomPadding: ViewModifier {
    let window: UUID

    func body(content: Content) -> some View {
        let room = AlborSplitFlight.of(window).room
        content
            .padding(.leading, room?.side == .left ? room?.width ?? 0 : 0)
            .padding(.trailing, room?.side == .right ? room?.width ?? 0 : 0)
    }
}

/// The page's card without the place kept free, for its shadow.
struct AlborRoomedCard: Shape {
    var leading: CGFloat
    var trailing: CGFloat
    let radius: CGFloat

    init(_ room: AlborSplitRoom?, radius: CGFloat) {
        leading = room?.side == .left ? room?.width ?? 0 : 0
        trailing = room?.side == .right ? room?.width ?? 0 : 0
        self.radius = radius
    }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(leading, trailing) }
        set { (leading, trailing) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        NookDesign.Radius.shape(radius).path(in: CGRect(x: rect.minX + leading, y: rect.minY, width: max(1, rect.width - leading - trailing), height: rect.height))
    }
}

/// A soft fill where the tab will be. No line, no words.
private struct AlborSplitRoomPlace: View {
    let window: UUID
    let top: CGFloat
    let inset: CGFloat
    let radius: CGFloat

    var body: some View {
        let place = AlborSplitFlight.of(window).place
        ZStack {
            // One for each side: crossing over, one fades out as the other comes.
            ForEach([SplitViewManager.Side.left, .right], id: \.self) { side in
                if let place, place.side == side {
                    NookDesign.Radius.shape(radius)
                        .fill(NookDesign.Surface.fillPressed)
                        .frame(width: max(0, place.width - AlborSplitMetrics.gap))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side == .left ? .leading : .trailing)
                        .transition(.opacity)
                }
            }
        }
        .padding(.top, top)
        .padding([.horizontal, .bottom], inset)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct AlborSplitDropArea: NSViewRepresentable {
    let browser: BrowserManager
    let window: UUID
    let inset: CGFloat

    func makeNSView(context: Context) -> SplitDropCaptureView { SplitDropCaptureView(frame: .zero) }
    func updateNSView(_ view: SplitDropCaptureView, context: Context) {
        view.browserManager = browser
        view.windowId = window
        view.inset = inset
    }
}
