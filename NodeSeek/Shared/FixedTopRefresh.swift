import SwiftUI
import UIKit

/// Refresh without any pull-down movement.
///
/// The list's bounce is turned off, so pulling at the top cannot move the content — there is
/// nothing left to jump when the refresh control engages. The pull is read from a drag gesture
/// instead, and the indicator floats over the list rather than opening a gap.
private struct FixedTopRefreshModifier: ViewModifier {
    let action: () async -> Void
    /// Distance from the top of the list to the indicator, used when no absolute position is set.
    var topPadding: CGFloat = 44
    /// Screen position shared by every list, so the indicator sits at the same height everywhere.
    var absoluteTop: CGFloat = 122

    @State private var isRefreshing = false
    @State private var isAtTop = true
    @State private var pull: CGFloat = 0
    @State private var refreshToken: UUID?
    /// Fired once per pull, the moment the threshold is crossed.
    @State private var didArm = false
    @State private var haptics = UIImpactFeedbackGenerator(style: .medium)

    private let threshold: CGFloat = 64

    func body(content: Content) -> some View {
        content
            .background {
                ScrollViewProbe { scrollView in
                    // No overscroll means no movement, and no movement means no jump.
                    scrollView.bounces = false
                    scrollView.alwaysBounceVertical = false
                }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top <= 1
            } action: { _, top in
                isAtTop = top
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        guard isAtTop, !isRefreshing, value.translation.height > 0 else { return }
                        pull = value.translation.height
                        // Nothing moves on screen, so the threshold has to be felt.
                        if pull >= threshold, !didArm {
                            didArm = true
                            haptics.impactOccurred()
                        }
                    }
                    .onEnded { _ in
                        let shouldRefresh = pull > threshold && !isRefreshing
                        pull = 0
                        didArm = false
                        guard shouldRefresh else { return }
                        isRefreshing = true
                        haptics.prepare()
                        let token = UUID()
                        refreshToken = token
                        Task {
                            await action()
                            if refreshToken == token { isRefreshing = false }
                        }
                        // A request that never answers must not leave the indicator spinning.
                        Task {
                            try? await Task.sleep(for: .seconds(15))
                            if refreshToken == token { isRefreshing = false }
                        }
                    }
            )
            .overlay(alignment: .top) {
                GeometryReader { geometry in
                    if isRefreshing {
                        indicator
                            .frame(maxWidth: .infinity)
                            // Measured against the window. Negative when the list starts below
                            // the target, which is how a page with a taller header still shows the
                            // indicator at the same height on screen.
                            .offset(y: absoluteTop - geometry.frame(in: .global).minY)
                    }
                }
                .allowsHitTesting(false)
            }
    }

    private var indicator: some View {
        ProgressView()
            .controlSize(.small)
            .padding(6)
            .background(.regularMaterial, in: .circle)
            // A hairline plus a deeper shadow: the material alone blurs into a card of a similar
            // tone, leaving the circle hard to make out.
            .overlay {
                Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.10), radius: 12, y: 3)
            .accessibilityLabel("正在刷新")
    }
}

extension View {
    /// Refreshes on a pull past the top without letting the content move at all.
    func fixedTopRefresh(topPadding: CGFloat = 44,
                         action: @escaping () async -> Void) -> some View {
        modifier(FixedTopRefreshModifier(action: action, topPadding: topPadding))
    }
}

private struct ScrollViewProbe: UIViewRepresentable {
    let onScrollView: (UIScrollView) -> Void

    func makeUIView(context: Context) -> ProbeView { ProbeView(onScrollView: onScrollView) }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onScrollView = onScrollView
        uiView.locate()
    }

    final class ProbeView: UIView {
        var onScrollView: (UIScrollView) -> Void

        init(onScrollView: @escaping (UIScrollView) -> Void) {
            self.onScrollView = onScrollView
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            locate()
        }

        func locate() {
            guard window != nil else { return }
            if let scroll = Self.nearestList(around: self) {
                onScrollView(scroll)
                return
            }
            // The scroll view may not be laid out yet; try again once it is.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, self.window != nil,
                      let scroll = Self.nearestList(around: self) else { return }
                self.onScrollView(scroll)
            }
        }

        /// The innermost scroll view whose frame covers this probe. A probe sits behind its list,
        /// not inside it, so ancestry alone cannot tell the two pages of a paging container apart.
        static func nearestList(around probe: UIView) -> UIScrollView? {
            guard let window = probe.window else { return nil }
            let point = probe.convert(CGPoint(x: probe.bounds.midX, y: probe.bounds.midY), to: window)
            var best: UIScrollView?
            var bestArea = CGFloat.greatestFiniteMagnitude
            func walk(_ node: UIView) {
                for sub in node.subviews {
                    if let scroll = sub as? UIScrollView, scroll.window === window {
                        let frame = scroll.convert(scroll.bounds, to: window)
                        let area = frame.width * frame.height
                        if frame.contains(point), area < bestArea {
                            bestArea = area
                            best = scroll
                        }
                    }
                    walk(sub)
                }
            }
            walk(window)
            return best
        }

        private static func list(in view: UIView) -> UIScrollView? {
            var best: UIScrollView?
            // Start below zero so a scroll view that has not measured its content yet still wins.
            var bestHeight: CGFloat = -1
            func walk(_ node: UIView) {
                for sub in node.subviews {
                    if let scroll = sub as? UIScrollView, scroll.bounds.width > 0,
                       scroll.contentSize.height > bestHeight {
                        bestHeight = scroll.contentSize.height
                        best = scroll
                    }
                    walk(sub)
                }
            }
            walk(view)
            return best
        }
    }
}
