import SwiftUI

/// Pull-to-refresh without the system control.
///
/// The system's `.refreshable` changes the scroll view's content inset the moment the pull passes
/// its threshold, which shifts everything at the top edge for a single frame — visible as a flash
/// on the pinned bar. This drives the refresh from the scroll offset instead and draws its own
/// indicator, so the content never moves.
private struct QuietRefreshModifier: ViewModifier {
    let isRefreshing: Bool
    let action: () async -> Void

    @State private var running = false

    func body(content: Content) -> some View {
        content
            // A Bool value means the closure runs only when the pull crosses the threshold,
            // not on every frame of the gesture.
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top < -64
            } action: { _, pulled in
                guard pulled, !running, !isRefreshing else { return }
                running = true
                Task {
                    await action()
                    running = false
                }
            }
            .overlay(alignment: .top) {
                if running || isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .padding(9)
                        .background(.regularMaterial, in: .circle)
                        .padding(.top, 6)
                        .allowsHitTesting(false)
                        .accessibilityLabel("正在刷新")
                }
            }
    }
}

extension View {
    /// Refreshes when the reader pulls past the top, without the system control's inset jump.
    func quietRefresh(isRefreshing: Bool, action: @escaping () async -> Void) -> some View {
        modifier(QuietRefreshModifier(isRefreshing: isRefreshing, action: action))
    }
}
