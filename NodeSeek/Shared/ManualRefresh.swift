import SwiftUI
import UIKit

/// Pull-to-refresh that owns the scroll view instead of going through `.refreshable`.
///
/// Measured on device, the system sets the inset and the offset in the same frame, so the content
/// leaps. Here the inset is opened and the offset compensated in that same frame — the content
/// does not move — and the travel into the gap is then animated over a third of a second.
private struct ManualRefreshModifier: ViewModifier {
    let action: () async -> Void

    @State private var controller = ManualRefreshController()
    @State private var isRefreshing = false

    private let gap: CGFloat = 60

    func body(content: Content) -> some View {
        content
            .background {
                ScrollViewProbe { scrollView in controller.scrollView = scrollView }
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top < -64
            } action: { _, pulled in
                guard pulled, !isRefreshing else { return }
                isRefreshing = true
                controller.open(gap: gap)
                Task {
                    await action()
                    controller.close(gap: gap)
                    isRefreshing = false
                }
            }
            .overlay(alignment: .top) {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.top, gap / 2 - 10)
                        .allowsHitTesting(false)
                        .accessibilityLabel("正在刷新")
                }
            }
    }
}

extension View {
    /// Refreshes on a pull past the top, opening the gap with an animation.
    func manualRefresh(action: @escaping () async -> Void) -> some View {
        modifier(ManualRefreshModifier(action: action))
    }
}

@MainActor
private final class ManualRefreshController {
    weak var scrollView: UIScrollView?

    /// Opens the gap without moving the content, then slides it in.
    func open(gap: CGFloat) {
        guard let scrollView else { return }
        scrollView.contentInset.top += gap
        // Cancel the shift the new inset would cause, in this same frame.
        scrollView.contentOffset.y -= gap
        UIView.animate(withDuration: 0.3, delay: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            scrollView.contentOffset.y = -scrollView.contentInset.top
        }
    }

    /// Closes the gap: the inset and the offset move together, so the content stays put.
    func close(gap: CGFloat) {
        guard let scrollView else { return }
        scrollView.contentInset.top = max(0, scrollView.contentInset.top - gap)
        scrollView.contentOffset.y = -scrollView.contentInset.top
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
            var parent = superview
            while let view = parent {
                if let scroll = Self.list(in: view) {
                    onScrollView(scroll)
                    return
                }
                parent = view.superview
            }
        }

        private static func list(in view: UIView) -> UIScrollView? {
            var best: UIScrollView?
            var bestHeight: CGFloat = 0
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
