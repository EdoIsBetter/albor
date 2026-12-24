// Licensed under GPL-3.0. See LICENSE.
//
//  AlborHelp.swift
//  NookUI
//
//  Every plain `.help` in this package is the AI panel's tooltip (see App/Albor/AlborHelp.swift).
//

#if os(macOS)
import AlborYabPanel
import SwiftUI

extension View {
    func help(_ text: String) -> some View { yabTip(text) }
}
#endif
