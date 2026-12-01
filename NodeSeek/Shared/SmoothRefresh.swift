import SwiftUI

/// Pull-to-refresh that opens its gap with an animation instead of a jump.
///
/// `.refreshable` sets the scroll view's content inset in a single frame when the pull passes its
/// threshold, so everything at the top edge shifts at once — the flash on the pinned bar. Here the
/// gap is a content margin that animates open and closed, and the indicator sits inside it.
private struct SmoothRefreshModifier: ViewModifier {
    let isRefreshing: Bool
    let action: () async -> Void

    @State private var active = false

    private let gap: CGFloat = 56

    func body(content: Content) -> some View {
        content
            .contentMargins(.top, active ? gap : 0, for: .scrollContent)
            .overlay(alignment: .top) {
                if active {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.top, gap / 2 - 10)
                        .allowsHitTesting(false)
                        .accessibilityLabel("正在刷新")
                        .transition(.opacity)
                }
            }
            // A Bool value keeps the closure off the per-frame path.
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top < -64
            } action: { _, pulled in
                guard pulled, !active, !isRefreshing else { return }
                withAnimation(.easeOut(duration: 0.25)) { active = true }
                Task {
                    await action()
                    withAnimation(.easeOut(duration: 0.25)) { active = false }
                }
            }
    }
}

extension View {
    /// Refreshes when the reader pulls past the top, opening the gap smoothly.
    func smoothRefresh(isRefreshing: Bool, action: @escaping () async -> Void) -> some View {
        modifier(SmoothRefreshModifier(isRefreshing: isRefreshing, action: action))
    }
}
