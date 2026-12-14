// Licensed under GPL-3.0. See LICENSE.
// Uses AlborPageFullScreen's native hosting pattern. The page cannot read or style the buttons.
import AppKit
import NookDesign
import NookUI
import NookWeb
import SwiftUI

extension FocusableWKWebView: AlborStrictReloadPresenting {
    func showStrictReloadNotice(_ visible: Bool) {
        subviews.filter { $0 is StrictReloadHost }.forEach { $0.removeFromSuperview() }
        guard visible, let session = owningSession else { return }
        let notice = StrictReloadHost(rootView: StrictReloadNotice(
            enabling: session.strictProtection,
            reload: { [weak self] in self?.reload() },
            dismiss: { [weak self] in self?.showStrictReloadNotice(false) }
        ))
        notice.translatesAutoresizingMaskIntoConstraints = false
        addSubview(notice, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            notice.centerXAnchor.constraint(equalTo: centerXAnchor),
            notice.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            notice.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor),
            notice.heightAnchor.constraint(equalToConstant: 28)
        ])
    }
}

private final class StrictReloadHost: NSHostingView<StrictReloadNotice> {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // A tab can be moved to another window while the notice is showing.
        rootView.ui = AlborPageFullScreen.windowUI(for: window)
    }
}

private struct StrictReloadNotice: View {
    let enabling: Bool
    let reload: () -> Void
    let dismiss: () -> Void
    var ui: AlborWindowUI?

    var body: some View {
        if ui?.pageFullScreen != true {
            HStack(spacing: 0) {
                Button(action: reload) {
                    HStack(spacing: 6) {
                        AlborIcon(.reload, size: 14)
                            .foregroundStyle(NookDesign.Surface.caution)
                        Text(enabling ? "Reload to turn on Strict protection" : "Reload to turn off Strict protection")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 4)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                Button(action: dismiss) {
                    AlborIcon(.close, size: 12)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Dismiss")
            }
            .buttonStyle(.plain)
            .background(NookDesign.Surface.caution.opacity(0.14), in: Capsule())
            .background(Color(nsColor: .windowBackgroundColor), in: Capsule())
        }
    }
}
