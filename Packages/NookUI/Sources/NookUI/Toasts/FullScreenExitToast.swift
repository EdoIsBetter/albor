// Licensed under GPL-3.0. See LICENSE.
//
//  FullScreenExitToast.swift
//  Albor
//
//  "Press Esc to exit full screen", shown for a moment when a page goes full screen in the window
//  (AlborPageFullScreen), as Chrome and Safari do.
//

import SwiftUI
import NookDesign

public struct FullScreenExitToast: View {
    public init() {}

    public var body: some View {
        ToastView {
            HStack(spacing: 6) {
                Text("Press")
                Text("esc")
                    .font(NookDesign.Font.secondary.monospaced())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(NookDesign.Surface.fill)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                    .overlay {
                        NookDesign.Radius.shape(NookDesign.Radius.sm)
                            .stroke(NookDesign.Surface.hairline, lineWidth: 1)
                    }
                Text("to exit full screen")
            }
            .font(NookDesign.Font.secondary)
            .foregroundStyle(.primary)
        }
        .environment(\.colorScheme, .dark)
    }
}
