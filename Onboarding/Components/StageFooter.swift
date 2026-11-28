// Licensed under GPL-3.0. See LICENSE.
//
//  StageFooter.swift
//  Nook
//
//  Created by Maciek Bagiński on 17/02/2026.
//

import NookDesign
import SwiftUI
import NookSettings

struct StageFooter: View {
    @Environment(\.alborSpaceTint) private var spaceTint
    var currentStage: Int
    var totalStages: Int = 3
    var isLoading: Bool = false
    var canGoBack = true
    var onContinue: () -> Void
    var onBack: () -> Void
    var onSkip: (() -> Void)? = nil

    var secondaryText: String {
        switch currentStage {
        case 0: return ""
        case 1: return "Skip"
        default: return "Back"
        }
    }

    var primaryText: String {
        if isLoading {
            return "Importing data..."
        } else if currentStage == totalStages - 1 {
            return "Start browsing"
        } else {
            switch currentStage {
            case 0: return "Get Started"
            case 1: return "Move your data"
            case 4: return AlborAgent.isConnected ? "Continue" : "Skip for now"
            default: return "Continue"
            }
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                onContinue()
            } label: {
                HStack {
                    Text(primaryText)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(value: Double(primaryText.count)))
                    if(isLoading) {
                        RoundedSpinner(color: .white)
                            .frame(width: 14, height: 14)
                    } else {
                        Image(systemName: "return")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                        
                    }

                }
                .padding(.vertical, 12)
                .padding(.horizontal, 24)
                // Albor brand v2: the main action in the space colour, muted, white text.
                .background(NookDesign.Surface.primary(tint: spaceTint), in: NookDesign.Radius.shape(NookDesign.Radius.control))
                .overlay(NookDesign.Radius.shape(NookDesign.Radius.control).strokeBorder(.white.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(ScaleButtonStyle())
            .disabled(isLoading)
            if currentStage != 0, canGoBack {
                Button {
                    if currentStage == 1, let onSkip { onSkip() } else { onBack() }
                } label: {
                    Text(secondaryText)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(12)
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
            }

        }
    }
}
