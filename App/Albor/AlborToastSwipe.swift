// Licensed under GPL-3.0. See LICENSE.
//
//  AlborToastSwipe.swift
//  Albor
//
//  Press a toast and swipe it away (owner, 22 Dec 2026). It follows the pointer; let go past the
//  threshold, or on a flick, left, right or up, and it carries on that way and is gone. Otherwise
//  it springs back. Down only gives a little. The threshold is Sonner's (github.com/emilkowalski/sonner).
//

import SwiftUI
import NookDesign
import NookUI

extension View {
    /// `held` is told when a drag starts and ends, so the toast's own timer can wait for it.
    func alborToastSwipe(held: @escaping (Bool) -> Void = { _ in }, dismiss: @escaping () -> Void) -> some View {
        modifier(AlborToastSwipe(held: held, dismiss: dismiss))
    }
}

/// Where a drag has a toast, and what letting go of it does.
enum AlborToastSwipeRule {
    static let threshold: CGFloat = 45
    /// A flick: where the pointer was heading, had it kept on.
    static let flick: CGFloat = threshold * 2
    /// How far past where it was let go a dismissed toast flies.
    static let flight: CGFloat = 160

    /// Under the pointer sideways and up; resisting downward, since nothing is that way.
    static func place(_ drag: CGSize) -> CGSize {
        guard drag.height > 0 else { return drag }
        let k = NookDesign.Motion.libraryRubberBand, d = AlborToastMetrics.minHeight
        return CGSize(width: drag.width, height: drag.height * k * d / (d + k * drag.height))
    }

    /// Travel in a direction that dismisses: left, right or up.
    private static func reach(_ v: CGSize) -> CGFloat { max(abs(v.width), -v.height) }

    static func dismisses(_ drag: CGSize, heading: CGSize) -> Bool {
        reach(heading) > flick || min(reach(drag), reach(heading)) > threshold
    }

    /// Straight on along the way it was thrown.
    static func gone(_ drag: CGSize, heading: CGSize) -> CGSize {
        let way = reach(heading) > flick ? heading : drag
        let up = min(way.height, 0)
        let length = max(hypot(way.width, up), 1)
        let from = place(drag)
        return CGSize(width: from.width + way.width / length * flight, height: from.height + up / length * flight)
    }
}

private struct AlborToastSwipe: ViewModifier {
    let held: (Bool) -> Void
    let dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragging = false
    @State private var offset = CGSize.zero
    @State private var leaving = false

    private var still: Bool { reduceMotion || NookDesign.Motion.isReduced }

    func body(content: Content) -> some View {
        content
            .offset(offset)
            .opacity(leaving ? 0 : 1)
            .allowsHitTesting(!leaving)
            // Ahead of the toast's own click and its buttons: a press that moves is a swipe, never a click.
            // Global: measured in the toast itself, the travel would change as the toast moves.
            .highPriorityGesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .updating($dragging) { _, state, _ in state = true }
                .onChanged { offset = AlborToastSwipeRule.place($0.translation) }
                .onEnded { release($0.translation, heading: $0.predictedEndTranslation) })
            // Also covers a drag the system takes away, which never ends.
            .onChange(of: dragging) { _, isDragging in
                if isDragging {
                    held(true)
                } else if !leaving {
                    held(false)
                    withAnimation(still ? nil : NookDesign.Motion.panel) { offset = .zero }
                }
            }
    }

    private func release(_ drag: CGSize, heading: CGSize) {
        guard AlborToastSwipeRule.dismisses(drag, heading: heading) else { return }
        // Without motion it fades where it was let go.
        withAnimation(still ? .linear(duration: 0.12) : .easeOut(duration: 0.18)) {
            leaving = true
            if !still { offset = AlborToastSwipeRule.gone(drag, heading: heading) }
        } completion: {
            dismiss()
        }
    }
}
