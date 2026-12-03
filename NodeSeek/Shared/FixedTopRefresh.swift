import SwiftUI
import UIKit

/// Refresh without any pull-down movement.
///
/// The list's bounce is turned off, so pulling at the top cannot move the content — there is
/// nothing left to jump when the refresh control engages. The pull is read from a drag gesture
/// instead, and the indicator floats over the list rather than opening a gap.
private struct FixedTopRefreshModifier: ViewModifier {
    let action: () async -> Void
    /// Distance from the top of the list to the indicator.
    var topPadding: CGFloat = 44

    @State private var controller = FixedTopRefreshController()
    @State private var isRefreshing = false
    @State private var isAtTop = true
    @State private var pull: CGFloat = 0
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
                        Task {
                            await action()
                            isRefreshing = false
                        }
                    }
            )
            .overlay(alignment: .top) {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .padding(9)
                        .background(.regularMaterial, in: .circle)
                        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                        .padding(.top, topPadding)
                        .allowsHitTesting(false)
                        .accessibilityLabel("正在刷新")
                }
            }
    }
}

extension View {
    /// Refreshes on a pull past the top without letting the content move at all.
    func fixedTopRefresh(topPadding: CGFloat = 44,
                         action: @escaping () async -> Void) -> some View {
        modifier(FixedTopRefreshModifier(action: action, topPadding: topPadding))
    }
}

@MainActor
private final class FixedTopRefreshController {}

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

        /// The closest scroll view that actually contains this probe — a sibling page in the same
        /// paging container must not win just because it has more content.
        static func nearestList(around probe: UIView) -> UIScrollView? {
            var parent = probe.superview
            while let view = parent {
                for sub in view.subviews {
                    if let scroll = sub as? UIScrollView, probe.isDescendant(of: scroll) {
                        return scroll
                    }
                }
                parent = view.superview
            }
            return nil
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
