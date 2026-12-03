import SwiftUI
import UIKit

/// Smooths the jump the refresh control causes when it engages.
///
/// Measured on device: the inset opens by 60pt and the content offset moves ~109pt in the same
/// frame, so the list leaps instead of travelling. This restores the pre-jump offset inside the
/// same run loop — the frame is never drawn at the new position — and then animates the travel.
private struct RefreshTravelModifier: ViewModifier {
    @State private var smoother = RefreshTravelSmoother()

    func body(content: Content) -> some View {
        content.background {
            ScrollViewProbe { scrollView in smoother.attach(to: scrollView) }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    /// Turns the refresh control's instant leap into a short animated travel.
    func smoothRefreshTravel() -> some View {
        modifier(RefreshTravelModifier())
    }
}

@MainActor
private final class RefreshTravelSmoother {
    private var insetObservation: NSKeyValueObservation?
    private var offsetObservation: NSKeyValueObservation?
    private weak var scrollView: UIScrollView?
    /// The last offset seen while the list was scrolling normally.
    private var stableOffset: CGFloat = 0

    func attach(to scrollView: UIScrollView) {
        guard self.scrollView !== scrollView else { return }
        self.scrollView = scrollView
        stableOffset = scrollView.contentOffset.y

        offsetObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] view, _ in
            guard let self else { return }
            // While refreshing, offsets move in leaps; keep the last calm value as the origin.
            guard view.refreshControl?.isRefreshing != true else { return }
            self.stableOffset = view.contentOffset.y
        }

        insetObservation = scrollView.observe(\.contentInset, options: [.old, .new]) { [weak self] view, change in
            guard let self,
                  let old = change.oldValue?.top,
                  let new = change.newValue?.top,
                  abs(new - old) > 20 else { return }

            // The resting place is the top of the content with the new gap open — not wherever the
            // system happened to leave the offset, which is what made the list leap.
            let target = -new
            let origin = self.stableOffset
            guard abs(target - origin) > 20 else { return }

            // Put the content back where it was, in this frame, then let it travel.
            view.contentOffset.y = origin
            UIView.animate(withDuration: 0.28, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction]) {
                view.contentOffset.y = target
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
