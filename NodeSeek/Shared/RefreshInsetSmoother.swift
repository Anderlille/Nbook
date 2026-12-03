import SwiftUI
import UIKit

/// Cancels the one-frame jump the refresh control makes when it opens or closes its gap.
///
/// `.refreshable` sets `contentInset.top` in a single frame, so every row moves at once. Observing
/// the inset lets us push `contentOffset` back by the same amount in the same run loop — the frame
/// is never drawn shifted — and then ease the offset into place so the gap still opens smoothly.
private struct RefreshInsetSmootherModifier: ViewModifier {
    @State private var smoother = RefreshInsetSmoother()

    func body(content: Content) -> some View {
        content.background {
            ScrollViewProbe { scrollView in smoother.attach(to: scrollView) }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    /// Smooths the refresh control's inset change without replacing the control.
    func smoothRefreshInset() -> some View {
        modifier(RefreshInsetSmootherModifier())
    }
}

@MainActor
private final class RefreshInsetSmoother {
    private var observation: NSKeyValueObservation?
    private weak var scrollView: UIScrollView?

    func attach(to scrollView: UIScrollView) {
        guard self.scrollView !== scrollView else { return }
        self.scrollView = scrollView
        observation = scrollView.observe(\.contentInset, options: [.old, .new]) { view, change in
            guard let old = change.oldValue?.top, let new = change.newValue?.top else { return }
            let delta = new - old
            // Only the refresh control moves the inset this much; keyboard and safe-area changes
            // stay untouched.
            guard abs(delta) > 20 else { return }

            var cancelled = view.contentOffset
            cancelled.y += delta
            view.setContentOffset(cancelled, animated: false)

            UIView.animate(withDuration: 0.25, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction]) {
                var settled = view.contentOffset
                settled.y -= delta
                view.contentOffset = settled
            }
        }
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
