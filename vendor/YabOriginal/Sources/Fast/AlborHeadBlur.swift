// Licensed under the Apache License, Version 2.0 (the Yab notice in this package applies).
//
//  AlborHeadBlur.swift
//  The turns going up under the chat's head inside Albor (owner, 23 Dec 2026: a blur, not a fade to grey, that comes
//  on gently). The blur itself grows, from none a little below the head to whole at the panel's top, so a line is never
//  seen sharp and blurred at once, as it is where one blur is faded in (EdgeBlur). At the panel's top edge the smear
//  eases away, so it doesn't end in a line. Only as far as the turns have gone under (ColumnEnds).

import AppKit
import SwiftUI

enum AlborHeadBlur {
    /// The blur at the panel's top edge, its most.
    static let radius: CGFloat = 20
    /// From the top: whole at the edge, none from `clear` on, growing all the way between (owner, 23 Dec 2026: a short
    /// blur, all of it gradient).
    static let whole: CGFloat = 0
    static let clear: CGFloat = ChatHead.listHeight + 28
    /// Where the plain fade of Reduce Transparency ends.
    static let plainClear: CGFloat = ChatHead.listHeight + 28
    /// Nothing of the turns down to `hidden` from the panel's top edge, all of them from `edge` on; the blur, which
    /// spreads back up over that, eases in over `lip`, where there is nothing sharp under it to show.
    static let hidden: CGFloat = 14
    static let edge: CGFloat = 48
    static let lip: CGFloat = 20

    /// A smoothstep.
    static func ease(_ t: CGFloat) -> CGFloat { let t = min(1, max(0, t)); return t * t * (3 - 2 * t) }
}

/// The turns' own alpha at the panel's top edge: nothing at the edge, whole from `AlborHeadBlur.edge` on.
struct AlborHeadEdge: View {
    @ObservedObject var ends: ColumnEnds
    /// Reduce Transparency: nothing shows through at all, down to the head's foot.
    let plain: Bool

    var body: some View {
        let height = plain ? AlborHeadBlur.plainClear : AlborHeadBlur.edge
        let from = plain ? AlborHeadBlur.plainClear - 42 : AlborHeadBlur.hidden
        VStack(spacing: 0) {
            LinearGradient(stops: (0...10).map { n in
                let at = CGFloat(n) / 10
                let on = AlborHeadBlur.ease((at * height - from) / (height - from))
                return .init(color: .black.opacity(1 - ends.depth.above * (1 - on)), location: at)
            }, startPoint: .top, endPoint: .bottom)
                .frame(height: height)
            Color.black
        }
    }
}

/// The growing blur, laid over the turns.
struct AlborHeadBlurOver: View {
    @ObservedObject var ends: ColumnEnds

    var body: some View {
        VStack(spacing: 0) {
            AlborGrowingBlur().frame(height: AlborHeadBlur.clear).opacity(ends.depth.above)
            Spacer(minLength: 0)
        }
        .allowsHitTesting(false)
    }
}

private struct AlborGrowingBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> AlborGrowingBlurView { AlborGrowingBlurView() }
    func updateNSView(_ view: AlborGrowingBlurView, context: Context) {}
}

/// Core Animation's backdrop, as EdgeBlurView's, with the blur whose radius follows a picture's alpha. Where the Mac
/// has no such filter, EdgeBlurView's one blur, faded in.
final class AlborGrowingBlurView: NSView {
    private var backdrop: CALayer?
    private let lip = CAGradientLayer()

    init() {
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        guard let backdrop = (NSClassFromString("CABackdropLayer") as? CALayer.Type)?.init(),
              let type = NSClassFromString("CAFilter") as? NSObject.Type,
              let blur = type.perform(NSSelectorFromString("filterWithType:"), with: "variableBlur")?.takeUnretainedValue() as? NSObject,
              let mask = Self.mask else {
            let plain = EdgeBlurView(radius: ColumnEnds.pinsBlur)
            plain.whole = AlborHeadBlur.whole / AlborHeadBlur.clear
            plain.autoresizingMask = [.width, .height]
            addSubview(plain)
            return
        }
        blur.setValue(AlborHeadBlur.radius, forKey: "inputRadius")
        blur.setValue(mask, forKey: "inputMaskImage")
        blur.setValue(true, forKey: "inputNormalizeEdges")
        backdrop.filters = [blur]
        let steps = (0...8).map { CGFloat($0) / 8 }
        lip.colors = steps.map { NSColor.black.withAlphaComponent(AlborHeadBlur.ease($0)).cgColor }
        lip.locations = steps.map { NSNumber(value: Double($0 * AlborHeadBlur.lip / AlborHeadBlur.clear)) }
        // A layer's y goes up on the Mac: the top edge is at 1.
        lip.startPoint = CGPoint(x: 0.5, y: 1)
        lip.endPoint = CGPoint(x: 0.5, y: 0)
        backdrop.mask = lip
        layer?.addSublayer(backdrop)
        self.backdrop = backdrop
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop?.frame = bounds
        lip.frame = bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        sharpen()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        sharpen()
    }

    /// At the screen's own scale: the lines not blurred yet stay sharp.
    private func sharpen() {
        guard let backdrop, let scale = window?.backingScaleFactor else { return }
        if backdrop.responds(to: NSSelectorFromString("setScale:")) { backdrop.setValue(scale, forKey: "scale") }
    }

    /// How much of the radius at each height, as alpha: the picture's first row is the top.
    private static let mask: CGImage? = {
        let rows = Int(AlborHeadBlur.clear) * 2, columns = 4
        guard let context = CGContext(data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        for row in 0..<rows {
            let y = (CGFloat(row) + 0.5) / 2
            // Squared: a point or two of blur already melts small words, so it comes on slowly from the clear end.
            let up = min(1, max(0, (AlborHeadBlur.clear - y) / (AlborHeadBlur.clear - AlborHeadBlur.whole)))
            let on = up * up
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: on))
            context.fill(CGRect(x: 0, y: rows - 1 - row, width: columns, height: 1))
        }
        return context.makeImage()
    }()
}
