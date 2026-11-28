// Licensed under GPL-3.0. See LICENSE.
//
//  WebsiteLoadingIndicator.swift
//  Nook
//
//  Created by Maciek Bagiński on 31/07/2025.
//

import SwiftUI
import NookDesign
import NookWeb
import NookSettings

struct WebsiteLoadingIndicator: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    /// Albor: Settings › Appearance › Loading line. Off keeps the strip, so nothing moves.
    @AppStorage(AlborPrefs.Key.showLoadingLine) private var showLine = true

    var body: some View {
        HStack {
            Spacer()
            Capsule()
                .fill(NookDesign.Surface.dawn)   // Albor: the loading light is dawn
                .frame(width: showLine ? indicatorWidth : 0, height: 3)
                .animation(NookDesign.Motion.spring, value: indicatorWidth)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .frame(height: AlborLayout.toolbarTop)  // Albor: the strip above the toolbar (plan §2b)
        
        
    }
    
    private var indicatorWidth: CGFloat {
        switch browserManager.tabs.selectedSession(in: windowState)?.loadingState {
        case .idle:
            return 50
        case .didStartProvisionalNavigation:
            return 150
        case .didCommit:
            return 300
        case .didFinish:
            return 0
        case .didFail:
            return 0
        case .didFailProvisionalNavigation:
            return 0
        case .none:
            return 0
        }
    }
}
