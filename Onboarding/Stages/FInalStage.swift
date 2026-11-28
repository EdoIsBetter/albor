// Licensed under GPL-3.0. See LICENSE.
//
//  FInalStage.swift
//  Nook
//
//  Created by Maciek Bagiński on 19/02/2026.
//

import SwiftUI

struct FinalStage: View {
    @ObservedObject var extensionManager: ExtensionManager

    var body: some View {
        let progress = extensionManager.listInstallProgress
        let isInstalling = progress.map { !$0.isDone } ?? false
        VStack(spacing: 24){
            AlborDoneCards()
            Text(isInstalling ? "Almost done" : "You're all set")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
            if !isInstalling {
                Text("Welcome to Albor. Your space is ready.")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
            if let progress {
                HStack(spacing: 8) {
                    Group {
                        if progress.isDone {
                            RoundedCheckmark()
                        } else {
                            RoundedSpinner(color: .white.opacity(0.6))
                        }
                    }
                    .frame(width: 16, height: 16)
                    Text(status(of: progress))
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.6))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: isInstalling)
    }

    private func status(of progress: ExtensionManager.ListInstallProgress) -> String {
        guard progress.isDone else {
            return "Installing \(progress.finished + 1) of \(progress.total) extensions"
        }
        let installed = progress.total - progress.failed
        if progress.failed > 0 {
            return "\(installed) of \(progress.total) extensions installed"
        }
        return installed == 1 ? "1 extension installed" : "\(installed) extensions installed"
    }
}

/// Albor brand v2's first-run illustration: stacked cards in the space colour holding the Dawn mark.
private struct AlborDoneCards: View {
    @Environment(\.alborSpaceTint) private var tint

    var body: some View {
        let color = tint ?? .white
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(color.opacity(0.35))
                .frame(width: 120, height: 92).rotationEffect(.degrees(-9)).offset(x: -16, y: 6)
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(color.opacity(0.55))
                .frame(width: 120, height: 92).rotationEffect(.degrees(7)).offset(x: 16, y: 2)
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(color.opacity(0.9))
                .frame(width: 120, height: 92)
                .overlay { AlborMark(glyph: 34) }
                .shadow(color: .black.opacity(0.25), radius: 14, y: 8)
        }
        .frame(height: 120)
    }
}
